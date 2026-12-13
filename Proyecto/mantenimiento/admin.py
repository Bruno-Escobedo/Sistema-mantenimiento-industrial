from django.contrib import admin
from django.db import connection
from .models import Area, Equipo, Tecnico, Repuesto


class CatalogoAdmin(admin.ModelAdmin):
    def autorizado(self, request):
        return request.user.is_superuser or request.user.groups.filter(name='Administrador').exists()

    def has_module_permission(self, request):
        return self.autorizado(request)

    def has_view_permission(self, request, obj=None):
        return self.autorizado(request)

    def has_add_permission(self, request):
        return self.autorizado(request)

    def has_change_permission(self, request, obj=None):
        return self.autorizado(request)

    def has_delete_permission(self, request, obj=None):
        return False

    def get_readonly_fields(self, request, obj=None):
        return (self.model._meta.pk.name,) if obj else ()


@admin.register(Area)
class AreaAdmin(CatalogoAdmin):
    list_display = ('id_area', 'nombre')
    search_fields = ('nombre',)


@admin.register(Equipo)
class EquipoAdmin(CatalogoAdmin):
    list_display = ('id_equipo', 'codigo', 'id_area', 'estado')
    search_fields = ('codigo',)
    list_filter = ('estado', 'id_area')

    def get_readonly_fields(self, request, obj=None):
        # El estado del equipo existente se actualiza por los triggers de órdenes.
        return ('id_equipo', 'estado') if obj else ()


@admin.register(Tecnico)
class TecnicoAdmin(CatalogoAdmin):
    list_display = ('id_tecnico', 'nombre', 'correo', 'activo')
    list_filter = ('activo',)
    search_fields = ('nombre', 'correo')

    def get_readonly_fields(self, request, obj=None):
        # Correo estable para asociar la cuenta Django con el técnico.
        return ('id_tecnico', 'correo') if obj else ()


@admin.register(Repuesto)
class RepuestoAdmin(CatalogoAdmin):
    list_display = ('id_repuesto', 'sku', 'existencia')
    search_fields = ('sku',)

    def save_model(self, request, obj, form, change):
        super().save_model(request, obj, form, change)
        # El admin guarda dentro de una transacción; el trigger ya registró el cambio.
        with connection.cursor() as cursor:
            cursor.execute("""UPDATE AuditoriaRepuestos SET Usuario = %s
                WHERE IdRegistro = (SELECT MAX(IdRegistro) FROM AuditoriaRepuestos WHERE IdRepuesto = %s)""",
                [request.user.email or request.user.username, obj.pk])


admin.site.site_header = 'Administración de mantenimiento industrial'
admin.site.site_title = 'CMMS'
admin.site.index_title = 'Catálogos, cuentas y permisos'


# El panel nativo queda como acceso de respaldo exclusivo del superusuario.
def permiso_admin_nativo(request):
    return request.user.is_active and request.user.is_staff and request.user.is_superuser

admin.site.has_permission = permiso_admin_nativo
