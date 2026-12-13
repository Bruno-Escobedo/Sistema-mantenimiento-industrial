"""Administración integrada. No requiere migraciones ni cambios en SQL."""
import re
import unicodedata

from django import forms
from django.contrib import messages
from django.contrib.auth import get_user_model
from django.contrib.auth.decorators import login_required
from django.contrib.auth.models import Group
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import PermissionDenied, ValidationError
from django.core.validators import MaxValueValidator
from django.db import DatabaseError, connection, transaction
from django.db.models import F
from django.shortcuts import get_object_or_404, redirect, render
from django.views.decorators.http import require_http_methods
from django.views.decorators.cache import never_cache

from .models import Area, Equipo, Tecnico, Repuesto
from .views import _obtener_rol

User = get_user_model()
ROLES = ('Tecnico', 'Supervisor', 'Administrador')
MAX_INT = 2147483647


def generar_id(modelo):
    if not connection.in_atomic_block:
        raise RuntimeError('generar_id requiere una transacción activa.')

    tabla = connection.ops.quote_name(modelo._meta.db_table)
    columna = connection.ops.quote_name(modelo._meta.pk.column)

    # En SQL Server se conserva el bloqueo hasta finalizar la transacción.
    bloqueo = '' if connection.vendor == 'sqlite' else ' WITH (TABLOCKX, HOLDLOCK)'
    with connection.cursor() as cursor:
        cursor.execute(
            f'SELECT MAX({columna}) FROM {tabla}{bloqueo}'
        )
        ultimo_id = cursor.fetchone()[0]

    nuevo_id = max(ultimo_id or 0, 0) + 1
    if nuevo_id > MAX_INT:
        raise ValidationError('Se alcanzó el límite de identificadores.')
    return nuevo_id


def partes_nombre(texto):
    texto = unicodedata.normalize('NFKD', texto.lower())
    texto = ''.join(c for c in texto if not unicodedata.combining(c))
    return re.findall(r'[^\W\d_]+', texto, flags=re.UNICODE)


def candidatos_usuario(nombre, apellidos, email):
    nombres = partes_nombre(nombre)
    apellidos = partes_nombre(apellidos)
    if not nombres or not apellidos:
        raise ValidationError('Escribe al menos un nombre y un apellido válidos.')
    opciones = [
        '.'.join([nombres[0], apellidos[0]]),
        '.'.join([nombres[0], *apellidos]),
        '.'.join([*nombres, *apellidos]),
        email.lower(),
    ]
    campo = User._meta.get_field('username')
    vistos = set()
    for opcion in opciones:
        if opcion in vistos or len(opcion) > campo.max_length:
            continue
        vistos.add(opcion)
        try:
            campo.clean(opcion, User())
        except ValidationError:
            continue
        yield opcion


def reservar_usuario(nombre, apellidos, email):
    # La reserva y el alta se realizan dentro de la misma transacción.
    if not connection.in_atomic_block:
        raise RuntimeError('Se requiere una transacción activa.')
    if connection.vendor != 'sqlite':
        tabla = connection.ops.quote_name(User._meta.db_table)
        columna = connection.ops.quote_name(User._meta.pk.column)
        with connection.cursor() as cursor:
            cursor.execute(f'SELECT MAX({columna}) FROM {tabla} WITH (TABLOCKX, HOLDLOCK)')
            cursor.fetchone()
    if User.objects.filter(email__iexact=email).exists():
        raise ValidationError('El correo ya está asociado a una cuenta.')
    for usuario in candidatos_usuario(nombre, apellidos, email):
        if not User.objects.filter(username__iexact=usuario).exists():
            return usuario
    raise ValidationError('No hay un nombre de acceso disponible. Usa un correo corporativo distinto y compatible como nombre de acceso.')


class Formulario(forms.Form):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        for field in self.fields.values():
            field.widget.attrs['class'] = 'form-select' if isinstance(field.widget, forms.Select) else 'form-control'


class CuentaForm(Formulario):
    first_name = forms.CharField(label='Nombre', max_length=150)
    last_name = forms.CharField(label='Apellidos', max_length=150, help_text='El usuario de acceso se genera con el nombre y los apellidos.')
    email = forms.EmailField(label='Correo', max_length=150)
    rol = forms.ChoiceField(label='Rol')
    clave = forms.CharField(label='Contraseña', widget=forms.PasswordInput(attrs={'autocomplete': 'new-password'}), strip=False)
    confirmacion = forms.CharField(label='Confirmar contraseña', widget=forms.PasswordInput(attrs={'autocomplete': 'new-password'}), strip=False)

    def __init__(self, *args, actor, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields['rol'].choices = opciones_roles(actor)

    def clean(self):
        data = super().clean()
        if data.get('clave') != data.get('confirmacion'):
            self.add_error('confirmacion', 'Las contraseñas no coinciden.')
        if data.get('first_name') and not partes_nombre(data['first_name']):
            self.add_error('first_name', 'Escribe un nombre válido.')
        if data.get('last_name') and not partes_nombre(data['last_name']):
            self.add_error('last_name', 'Escribe un apellido válido.')
        if data.get('clave') and data.get('first_name') and data.get('last_name'):
            candidato = User(email=data.get('email', ''), first_name=data['first_name'], last_name=data['last_name'])
            try:
                validate_password(data['clave'], candidato)
            except ValidationError as exc:
                self.add_error('clave', exc)
        if data.get('email') and User.objects.filter(email__iexact=data['email']).exists():
            self.add_error('email', 'El correo ya está asociado a una cuenta.')
        return data


class RolForm(Formulario):
    rol = forms.ChoiceField(label='Rol')
    def __init__(self, *args, actor, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields['rol'].choices = opciones_roles(actor, incluir_invitado=True)


class ClaveForm(Formulario):
    clave = forms.CharField(label='Nueva contraseña', widget=forms.PasswordInput(attrs={'autocomplete': 'new-password'}), strip=False)
    confirmacion = forms.CharField(label='Confirmar contraseña', widget=forms.PasswordInput(attrs={'autocomplete': 'new-password'}), strip=False)
    def __init__(self, *args, usuario, **kwargs):
        self.usuario = usuario
        super().__init__(*args, **kwargs)
    def clean(self):
        data = super().clean()
        if data.get('clave') != data.get('confirmacion'):
            self.add_error('confirmacion', 'Las contraseñas no coinciden.')
        if data.get('clave'):
            try:
                validate_password(data['clave'], self.usuario)
            except ValidationError as exc:
                self.add_error('clave', exc)
        return data


def opciones_roles(actor, incluir_invitado=False):
    roles = ROLES if actor.is_superuser else ROLES[:2]
    result = [(r, 'Técnico' if r == 'Tecnico' else r) for r in roles]
    return result + ([('Invitado', 'Invitado')] if incluir_invitado else [])


def puede_gestionar(actor, usuario):
    # No se modifica la propia cuenta ni un superusuario desde este módulo.
    return (actor.pk != usuario.pk and not usuario.is_superuser and
            (actor.is_superuser or _obtener_rol(usuario) != 'Administrador'))


def aplicar_rol(usuario, rol):
    usuario.groups.clear()
    if rol in ROLES:
        usuario.groups.add(Group.objects.get_or_create(name=rol)[0])
    # No se heredan permisos individuales de un rol previo.
    usuario.user_permissions.clear()
    usuario.is_staff = rol == 'Administrador'
    usuario.save(update_fields=['is_staff'])


def comprobar_tecnico(email, excluir=None):
    cuentas = User.objects.filter(email__iexact=email)
    if excluir is not None:
        cuentas = cuentas.exclude(pk=excluir)
    if cuentas.exists():
        raise ValidationError('El correo ya está vinculado a otra cuenta.')
    if not Tecnico.objects.filter(correo__iexact=email, activo=True).exists():
        raise ValidationError('Debe existir un técnico activo con ese correo en el catálogo.')


def formulario_catalogo(modelo, campos, datos=None, instancia=None):
    clase = forms.modelform_factory(modelo, fields=campos)
    formulario = clase(datos, instance=instancia, prefix="editar" if instancia is not None else "alta")
    for campo in formulario.fields.values():
        if isinstance(campo, forms.IntegerField):
            campo.max_value = MAX_INT
            campo.validators.append(MaxValueValidator(MAX_INT))
        campo.widget.attrs['class'] = ('form-select' if isinstance(campo.widget, forms.Select) else 'form-check-input' if isinstance(campo.widget, forms.CheckboxInput) else 'form-control')
    return formulario


CATALOGOS = {
    'areas': (Area, ('nombre',), ('nombre',), 'Áreas'),
    'equipos': (Equipo, ('id_area', 'codigo', 'estado'), ('id_area', 'codigo'), 'Equipos'),
    'tecnicos': (Tecnico, ('nombre', 'correo', 'activo'), ('nombre', 'activo'), 'Técnicos'),
    'repuestos': (Repuesto, ('sku', 'existencia'), ('sku',), 'Repuestos'),
}


class InventarioForm(Formulario):
    cantidad = forms.IntegerField(label='Unidades a agregar', min_value=1, max_value=MAX_INT)


def registrar_actor_repuesto(pk, actor):
    # Se usa la misma estrategia de auditoría del admin original, dentro de la transacción.
    with connection.cursor() as cursor:
        cursor.execute('''UPDATE AuditoriaRepuestos SET Usuario = %s
            WHERE IdRegistro = (SELECT MAX(IdRegistro) FROM AuditoriaRepuestos WHERE IdRepuesto = %s)''',
            [actor.email or actor.username, pk])


@login_required
@never_cache
@require_http_methods(['GET', 'POST'])
def administracion(request):
    actor = request.user
    if _obtener_rol(actor) != 'Administrador':
        raise PermissionDenied
    seccion = request.GET.get('seccion', 'usuarios')
    if seccion not in ('usuarios', *CATALOGOS):
        seccion = 'usuarios'
    accion = request.POST.get('accion', '') if request.method == 'POST' else ''
    datos = request.POST if request.method == 'POST' else None
    cuenta_form = CuentaForm(datos if accion == 'crear_usuario' else None, actor=actor, prefix='cuenta')
    edicion = None
    editar_form = None
    clave_form = None
    rol_form = None
    inventario_form = None
    catalogo_form = None
    filas = []

    try:
        if seccion == 'usuarios':
            if accion == 'crear_usuario' and cuenta_form.is_valid():
                d = cuenta_form.cleaned_data
                with transaction.atomic():
                    username = reservar_usuario(d['first_name'], d['last_name'], d['email'])
                    if d['rol'] == 'Tecnico':
                        tecnico = Tecnico.objects.filter(correo__iexact=d['email']).first()
                        if tecnico is None:
                            tecnico = Tecnico(id_tecnico=generar_id(Tecnico), nombre=(d['first_name']+' '+d['last_name']).strip(), correo=d['email'], activo=True)
                            tecnico.full_clean()
                            tecnico.save(force_insert=True)
                        if not tecnico.activo:
                            raise ValidationError('El técnico del catálogo está inactivo.')
                        comprobar_tecnico(d['email'])
                    usuario = User(username=username, first_name=d['first_name'], last_name=d['last_name'], email=d['email'], is_active=True)
                    validate_password(d['clave'], usuario)
                    usuario.set_password(d['clave'])
                    usuario.save(force_insert=True)
                    aplicar_rol(usuario, d['rol'])
                messages.success(request, f'Usuario creado y rol asignado correctamente. Nombre de acceso: {usuario.username}.')
                return redirect('administracion')
            pk = request.POST.get('usuario_id') if accion in ('rol','clave','estado') else request.GET.get('editar')
            if pk:
                if not str(pk).isdigit():
                    raise ValidationError('Identificador de usuario inválido.')
                edicion = get_object_or_404(User, pk=int(pk))
                if not puede_gestionar(actor, edicion):
                    raise PermissionDenied
                rol_form = RolForm(datos if accion == 'rol' else None, actor=actor, initial={'rol':_obtener_rol(edicion)}, prefix='rol')
                clave_form = ClaveForm(datos if accion == 'clave' else None, usuario=edicion, prefix='clave')
                if accion in ('rol', 'clave', 'estado'):
                    with transaction.atomic():
                        # Revalidación en servidor de la cuenta objetivo y del permiso.
                        edicion = User.objects.select_for_update().get(pk=edicion.pk)
                        if not puede_gestionar(actor, edicion):
                            raise PermissionDenied
                        if accion == 'rol' and rol_form.is_valid():
                            rol = rol_form.cleaned_data['rol']
                            if rol == 'Tecnico':
                                comprobar_tecnico(edicion.email, excluir=edicion.pk)
                            aplicar_rol(edicion, rol)
                        elif accion == 'clave' and clave_form.is_valid():
                            edicion.set_password(clave_form.cleaned_data['clave'])
                            edicion.save(update_fields=['password'])
                        elif accion == 'estado':
                            edicion.is_active = not edicion.is_active
                            edicion.save(update_fields=['is_active'])
                        else:
                            # Mantener formulario con errores, sin cambios.
                            accion = ''
                    if accion:
                        messages.success(request, 'Cuenta actualizada correctamente.')
                        return redirect('administracion')
        else:
            modelo, campos_alta, campos_edicion, titulo = CATALOGOS[seccion]
            catalogo_form = formulario_catalogo(modelo, campos_alta, datos if accion == 'crear_catalogo' else None)
            if accion == 'crear_catalogo' and catalogo_form.is_valid():
                with transaction.atomic():
                    obj = catalogo_form.save(commit=False)
                    obj.pk = generar_id(modelo)
                    obj.full_clean()
                    obj.save(force_insert=True)
                    if seccion == 'repuestos':
                        registrar_actor_repuesto(obj.pk, actor)
                messages.success(request, 'Registro agregado correctamente.')
                return redirect(request.path + '?seccion=' + seccion)
            pk = request.POST.get('registro_id') if accion in ('editar_catalogo','reabastecer') else request.GET.get('editar')
            if pk:
                if not str(pk).isdigit():
                    raise ValidationError('Identificador de registro inválido.')
                edicion = get_object_or_404(modelo, pk=int(pk))
                editar_form = formulario_catalogo(modelo, campos_edicion, datos if accion == 'editar_catalogo' else None, edicion)
                if seccion == 'repuestos':
                    inventario_form = InventarioForm(datos if accion == 'reabastecer' else None, prefix='stock')
                if accion == 'editar_catalogo' and editar_form.is_valid():
                    with transaction.atomic():
                        # Actualizar solo campos editables, nunca estado de equipo o stock de forma accidental.
                        obj = editar_form.save(commit=False)
                        if editar_form.changed_data:
                            obj.save(update_fields=editar_form.changed_data)
                            if seccion == 'repuestos':
                                registrar_actor_repuesto(obj.pk, actor)
                    messages.success(request, 'Registro actualizado correctamente.')
                    return redirect(request.path + '?seccion=' + seccion)
                if accion == 'reabastecer' and seccion == 'repuestos' and inventario_form.is_valid():
                    cantidad = inventario_form.cleaned_data['cantidad']
                    with transaction.atomic():
                        afectados = Repuesto.objects.filter(pk=edicion.pk, existencia__lte=MAX_INT-cantidad).update(existencia=F('existencia')+cantidad)
                        if afectados != 1:
                            raise ValidationError('La cantidad supera el límite permitido.')
                        registrar_actor_repuesto(edicion.pk, actor)
                    messages.success(request, 'Existencia incrementada correctamente.')
                    return redirect(request.path + '?seccion=repuestos')
    except ValidationError as exc:
        messages.error(request, ' '.join(exc.messages))
    except DatabaseError:
        messages.error(request, 'No se completó la operación. Revisa identificadores, valores duplicados y restricciones de SQL Server.')

    if seccion == 'usuarios':
        for u in User.objects.all().prefetch_related('groups').order_by('username'):
            filas.append({'pk':u.pk,'usuario':u.username,'nombre':u.get_full_name(),'correo':u.email,'rol':_obtener_rol(u),'activo':u.is_active,'superusuario':u.is_superuser,'editable':puede_gestionar(actor,u)})
    else:
        modelo = CATALOGOS[seccion][0]
        qs = modelo.objects.all().order_by('pk')
        if seccion == 'equipos':
            qs = qs.select_related('id_area')
        for obj in qs:
            if seccion == 'areas': valores = (obj.pk, obj.nombre)
            elif seccion == 'equipos': valores = (obj.pk, obj.codigo, obj.id_area.nombre, obj.estado)
            elif seccion == 'tecnicos': valores = (obj.pk, obj.nombre, obj.correo, 'Activo' if obj.activo else 'Inactivo')
            else: valores = (obj.pk, obj.sku, obj.existencia)
            filas.append({'pk':obj.pk,'valores':valores})
    columnas = {'areas':('ID','Nombre'), 'equipos':('ID','Código','Área','Estado'), 'tecnicos':('ID','Nombre','Correo','Estado'), 'repuestos':('ID','SKU','Existencia')}.get(seccion, ())
    return render(request, 'mantenimiento/administracion.html', {
        'rol':'Administrador','seccion':seccion,'filas':filas,'columnas':columnas,
        'catalogos':[(k,v[3]) for k,v in CATALOGOS.items()], 'cuenta_form':cuenta_form,
        'catalogo_form':catalogo_form,'edicion':edicion,'editar_form':editar_form,
        'rol_form':rol_form,'clave_form':clave_form,'inventario_form':inventario_form,
    })
