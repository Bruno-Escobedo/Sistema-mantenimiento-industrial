from datetime import date
from django.views.decorators.http import require_POST
from django.shortcuts import render, redirect, get_object_or_404
from django.contrib.auth.decorators import login_required
from django.contrib import messages
from django.core.exceptions import PermissionDenied
from django.db import connection, DatabaseError
from .models import Equipo, Tecnico, Orden, Repuesto


def _obtener_rol(user):
    if user.is_superuser or user.groups.filter(name='Administrador').exists():
        return 'Administrador'
    if user.groups.filter(name='Supervisor').exists():
        return 'Supervisor'
    if user.groups.filter(name='Tecnico').exists():
        return 'Tecnico'
    return 'Invitado'


def _estilizar_error(msg):
    """Convierte errores de SQL Server en (etiqueta, descripcion_corta, clase_badge)."""
    texto = str(msg)
    if "PRIMARY KEY" in texto or "duplicate key" in texto:
        return ("ID Duplicado", "La orden ya se encontraba registrada en el sistema.", "warning text-dark")
    if "Existencia insuficiente" in texto or "CK_Repuestos_Existencia" in texto or ("CHECK constraint" in texto and "Existencia" in texto):
        return ("Sin Stock", "Cantidad solicitada mayor a la existencia disponible en almacén.", "danger")
    if "Acceso denegado" in texto:
        return ("Sin Permisos", "Rol no autorizado para ejecutar esta operación.", "dark")
    if "estado Asignada" in texto:
        return ("Orden sin Técnico", "La orden debe estar en estado Asignada antes de cerrarla.", "info text-dark")
    if "estado Abierta" in texto:
        return ("Orden no Disponible", "La orden ya fue asignada o cerrada previamente.", "info text-dark")
    if "inactivo" in texto:
        return ("Técnico Inactivo", "El técnico seleccionado no está activo en planta.", "secondary")
    return ("Aviso del Sistema", "No fue posible completar la operación. Revisa los datos o consulta el registro de errores en SQL Server.", "danger")


def _ejecutar_sp_transaccional(cursor, sql, params):
    """
    Recorre todos los resultados de pyodbc hasta completar el procedimiento.
    Si SQL devuelve un error, lo presenta después de consumir los resultados.
    """
    cursor.execute(sql, params)
    while True:
        if cursor.description:
            fila = cursor.fetchone()
            if fila and fila[0]:
                error_msg = str(fila[0])
                while cursor.nextset():
                    pass
                return False, error_msg
        if not cursor.nextset():
            break
    return True, None


def _contexto_operativo(request):
    rol = _obtener_rol(request.user)
    ordenes = Orden.objects.select_related('id_equipo__id_area', 'id_tecnico').all().order_by('-id_orden')
    if rol == 'Tecnico':
        ordenes = ordenes.filter(id_tecnico__correo=request.user.email, id_tecnico__activo=True)
    elif rol == 'Invitado':
        ordenes = ordenes.none()
    equipos = Equipo.objects.select_related('id_area').all().order_by('codigo') if rol != 'Invitado' else Equipo.objects.none()
    tecnicos = Tecnico.objects.filter(activo=True).order_by('nombre') if rol in ('Administrador', 'Supervisor') else Tecnico.objects.none()
    repuestos = Repuesto.objects.all().order_by('sku') if rol != 'Invitado' else Repuesto.objects.none()

    return {
        'rol': rol,
        'ordenes': ordenes,
        'equipos': equipos,
        'tecnicos': tecnicos,
        'repuestos': repuestos,
    }


def _estados_resumen(queryset, estados):
    total = queryset.count()
    resultado = []
    for nombre, clase in estados:
        cantidad = queryset.filter(estado=nombre).count()
        resultado.append((nombre, cantidad, clase, round(100 * cantidad / total) if total else 0))
    return resultado


@login_required
def dashboard(request):
    contexto = _contexto_operativo(request)
    if contexto['rol'] != 'Invitado':
        ordenes, equipos, repuestos = (contexto[k] for k in ('ordenes', 'equipos', 'repuestos'))
        contexto['resumen'] = {
            'ordenes': ordenes.count(),
            'equipos': equipos.count(),
            'repuestos': repuestos.count(),
            'asignadas': ordenes.filter(estado='Asignada').count(),
            'con_stock': repuestos.filter(existencia__gt=0).count(),
            'sin_stock': repuestos.filter(existencia=0).count(),
            'tecnicos': contexto['tecnicos'].count(),
            'estados_orden': _estados_resumen(ordenes, [('Abierta', 'overview-amber'), ('Asignada', 'overview-blue'), ('Cerrada', 'overview-green')]),
            'estados_equipo': _estados_resumen(equipos, [('Operativo', 'overview-green'), ('En Mantenimiento', 'overview-blue'), ('Fuera de Servicio', 'overview-red')]),
        }
    return render(request, 'mantenimiento/dashboard.html', contexto)


@login_required
def ordenes(request):
    return render(request, 'mantenimiento/ordenes.html', _contexto_operativo(request))


@login_required
def equipos(request):
    return render(request, 'mantenimiento/equipos.html', _contexto_operativo(request))


@login_required
def inventario(request):
    return render(request, 'mantenimiento/inventario.html', _contexto_operativo(request))


@login_required
@require_POST
def abrir_orden(request):
    if request.method == 'POST':
        rol = _obtener_rol(request.user)
        if rol not in ('Administrador', 'Supervisor'):
            raise PermissionDenied
        usuario = request.user.email if rol == 'Tecnico' else (request.user.email or request.user.username)
        try:
            id_equipo = int(request.POST.get('id_equipo') or '')
            prioridad = int(request.POST.get('prioridad') or '')
        except ValueError:
            messages.error(request, "Selecciona un equipo y una prioridad válidos.")
            return redirect('ordenes')
        if prioridad not in (1, 2, 3, 4):
            messages.error(request, "Prioridad inválida.")
            return redirect('ordenes')

        with connection.cursor() as cursor:
            try:
                ok, error_msg = _ejecutar_sp_transaccional(
                    cursor,
                    "EXEC AbrirOrden @IdEquipo=%s, @Prioridad=%s, @Rol=%s, @Usuario=%s",
                    [id_equipo, prioridad, rol, usuario]
                )
                if ok:
                    messages.success(request, "Orden generada correctamente.")
                else:
                    etiqueta, detalle, _ = _estilizar_error(error_msg)
                    messages.error(request, f"{etiqueta}: {detalle}")
            except DatabaseError as e:
                etiqueta, detalle, _ = _estilizar_error(str(e))
                messages.error(request, f"{etiqueta}: {detalle}")

    return redirect('ordenes')


@login_required
@require_POST
def asignar_tecnico(request):
    if request.method == 'POST':
        rol = _obtener_rol(request.user)
        if rol not in ('Administrador', 'Supervisor'):
            raise PermissionDenied
        usuario = request.user.email if rol == 'Tecnico' else (request.user.email or request.user.username)
        id_orden_raw = request.POST.get('id_orden')
        if not id_orden_raw:
            messages.warning(request, "Sin órdenes abiertas: No hay órdenes pendientes de asignación.")
            return redirect('ordenes')

        try:
            id_orden = int(id_orden_raw)
            id_tecnico = int(request.POST.get('id_tecnico') or '')
            prioridad = int(request.POST.get('prioridad') or '')
        except ValueError:
            messages.error(request, "Selecciona una orden, técnico y prioridad válidos.")
            return redirect('ordenes')
        if prioridad not in (1, 2, 3, 4):
            messages.error(request, "Prioridad inválida.")
            return redirect('ordenes')

        with connection.cursor() as cursor:
            try:
                ok, error_msg = _ejecutar_sp_transaccional(
                    cursor,
                    "EXEC AsignarTecnico @IdOrden=%s, @IdTecnico=%s, @Prioridad=%s, @Rol=%s, @Usuario=%s",
                    [id_orden, id_tecnico, prioridad, rol, usuario]
                )
                if ok:
                    messages.success(request, "Técnico asignado correctamente.")
                else:
                    etiqueta, detalle, _ = _estilizar_error(error_msg)
                    messages.error(request, f"{etiqueta}: {detalle}")
            except DatabaseError as e:
                etiqueta, detalle, _ = _estilizar_error(str(e))
                messages.error(request, f"{etiqueta}: {detalle}")

    return redirect('ordenes')


@login_required
@require_POST
def cerrar_orden(request):
    if request.method == 'POST':
        rol = _obtener_rol(request.user)
        if rol not in ('Administrador', 'Tecnico'):
            raise PermissionDenied
        usuario = request.user.email if rol == 'Tecnico' else (request.user.email or request.user.username)
        id_orden_raw = request.POST.get('id_orden')
        if not id_orden_raw:
            messages.warning(request, "Sin órdenes asignadas: Asigna un técnico antes de cerrar una orden.")
            return redirect('ordenes')

        diagnostico = (request.POST.get('diagnostico') or '').strip()
        nota_tecnica = (request.POST.get('nota_tecnica') or '').strip()
        if not diagnostico or not nota_tecnica or len(diagnostico) > 500 or len(nota_tecnica) > 500:
            messages.error(request, "Escribe el diagnóstico y la nota técnica (máximo 500 caracteres cada uno).")
            return redirect('ordenes')

        try:
            id_orden = int(id_orden_raw)
            consumos = []
            for sufijo in ('', '2', '3'):
                repuesto = int(request.POST['id_repuesto' + sufijo]) if request.POST.get('id_repuesto' + sufijo) else None
                cantidad = int(request.POST.get('cantidad_usada' + sufijo) or 0)
                if (repuesto is not None and cantidad <= 0) or (repuesto is None and cantidad != 0):
                    raise ValueError
                if repuesto is not None:
                    consumos.append((repuesto, cantidad))
            # Orden estable de actualización de repuestos y consolidación de repetidos.
            agrupados = {}
            for repuesto, cantidad in consumos:
                agrupados[repuesto] = agrupados.get(repuesto, 0) + cantidad
            consumos = sorted(agrupados.items())
            if any(c > 2147483647 for _, c in consumos):
                raise ValueError
            total = sum(c for _, c in consumos)
            consumos += [(None, None)] * (3 - len(consumos))
        except ValueError:
            messages.error(request, "Orden, repuesto o cantidad inválidos. Indica cantidades positivas.")
            return redirect('ordenes')

        # SQL Server valida las existencias en la misma transacción del cierre.
        with connection.cursor() as cursor:
            try:
                ok, error_msg = _ejecutar_sp_transaccional(
                    cursor,
                    """EXEC CerrarOrdenConIntervencion
                        @IdOrden=%s, @Diagnostico=%s, @NotaTecnica=%s,
                        @IdRepuesto=%s, @Cantidad=%s, @Rol=%s, @Usuario=%s,
                        @IdRepuesto2=%s, @Cantidad2=%s, @IdRepuesto3=%s, @Cantidad3=%s""",
                    [id_orden, diagnostico, nota_tecnica, *consumos[0], rol, usuario, *consumos[1], *consumos[2]]
                )
                if ok:
                    if total:
                        messages.success(
                            request,
                            f"Orden cerrada, evidencia cifrada con AES-256 y {total} unidad(es) descontada(s) del inventario."
                        )
                    else:
                        messages.success(request, "Orden cerrada y evidencia protegida con cifrado AES-256.")
                else:
                    etiqueta, detalle, _ = _estilizar_error(error_msg)
                    messages.error(request, f"{etiqueta}: {detalle}")
            except DatabaseError as e:
                etiqueta, detalle, _ = _estilizar_error(str(e))
                messages.error(request, f"{etiqueta}: {detalle}")

    return redirect('ordenes')


@login_required
def ver_intervencion(request, id_orden):
    rol = _obtener_rol(request.user)
    if rol not in ('Administrador', 'Supervisor', 'Tecnico'):
        raise PermissionDenied
    ordenes = Orden.objects.all()
    if rol == 'Tecnico':
        ordenes = ordenes.filter(id_tecnico__correo=request.user.email, id_tecnico__activo=True)
    orden = get_object_or_404(ordenes, pk=id_orden)
    intervencion = None

    with connection.cursor() as cursor:
        try:
            cursor.execute("EXEC ConsultarIntervencionDescifrada @IdOrden=%s, @Rol=%s, @Usuario=%s", [id_orden, rol, request.user.email])
            row = cursor.fetchone()
            if row:
                columnas = [col[0] for col in cursor.description]
                datos = dict(zip(columnas, row))
                if isinstance(datos.get('DiagnosticoCifrado'), (bytes, bytearray)):
                    hex_str = datos['DiagnosticoCifrado'].hex().upper()
                    datos['DiagnosticoCifrado'] = f"0x{hex_str[:48]}..."
                intervencion = datos
            while cursor.nextset():
                pass
        except DatabaseError as e:
            messages.error(request, "No fue posible consultar la intervención.")

    return render(request, 'mantenimiento/detalle_intervencion.html', {
        'rol': rol,
        'orden': orden,
        'intervencion': intervencion,
    })


@login_required
def reportes(request):
    rol = _obtener_rol(request.user)
    if rol not in ('Administrador', 'Supervisor'):
        raise PermissionDenied

    try:
        anio = int(request.GET.get('anio', date.today().year))
        if not 1900 <= anio <= 9998:
            raise ValueError
    except (ValueError, TypeError):
        anio = date.today().year

    def ejecutar_consulta(sql, params=None):
        with connection.cursor() as cursor:
            cursor.execute(sql, params or [])
            cols = [col[0] for col in cursor.description]
            rows = cursor.fetchall()
            return cols, rows

    cols_gb, rows_gb = ejecutar_consulta("EXEC ReporteFallasPorArea")
    cols_pivot, rows_pivot = ejecutar_consulta("EXEC ReporteCierresPivot %s, %s", [date(anio, 1, 1), date(anio + 1, 1, 1)])
    cols_case, rows_case = ejecutar_consulta("EXEC HistorialEquipos")
    _, rows_err_raw = ejecutar_consulta(
        "SELECT TOP 20 IdError, Procedimiento, MensajeError, Usuario, Fecha FROM RegistroErrores ORDER BY IdError DESC"
    )

    rows_err = []
    for r in rows_err_raw:
        etiqueta, detalle, badge = _estilizar_error(r[2])
        rows_err.append({
            'id': r[0],
            'procedimiento': r[1],
            'etiqueta': etiqueta,
            'detalle': detalle,
            'badge': badge,
            'usuario': r[3],
            'fecha': r[4],
        })

    auditorias = []
    for titulo, tabla in [('Órdenes', 'AuditoriaOrdenes'), ('Intervenciones', 'AuditoriaIntervenciones'), ('Repuestos', 'AuditoriaRepuestos')]:
        cols, filas = ejecutar_consulta(f"SELECT TOP 20 * FROM {tabla} ORDER BY IdRegistro DESC")
        auditorias.append((titulo, cols, filas))

    return render(request, 'mantenimiento/reportes.html', {
        'rol': rol,
        'anio': anio,
        'cols_gb': cols_gb, 'rows_gb': rows_gb,
        'cols_pivot': cols_pivot, 'rows_pivot': rows_pivot,
        'cols_case': cols_case, 'rows_case': rows_case,
        'rows_err': rows_err, 'auditorias': auditorias,
    })