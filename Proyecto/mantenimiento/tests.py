from datetime import date
from types import SimpleNamespace
from unittest.mock import patch, MagicMock
from django.test import SimpleTestCase, RequestFactory
from django.core.exceptions import PermissionDenied
from django.contrib.messages.storage.fallback import FallbackStorage
from django.template.loader import get_template
from . import views


class PruebasAplicacion(SimpleTestCase):
    def setUp(self):
        self.factory = RequestFactory()

    def solicitud(self, data=None, email='carlos.mendoza@planta.com'):
        req = self.factory.post('/cerrar/', data or {})
        req.user = SimpleNamespace(is_authenticated=True, email=email, username='carlos')
        req.session = {}
        req._messages = FallbackStorage(req)
        return req

    def test_plantillas_compilan(self):
        for nombre in ('base', 'dashboard', 'detalle_intervencion', 'reportes', 'login'):
            with self.subTest(nombre=nombre):
                get_template('mantenimiento/' + nombre + '.html')

    def test_invitado_no_abre_asigna_ni_cierra(self):
        with patch.object(views, '_obtener_rol', return_value='Invitado'):
            for vista in (views.abrir_orden, views.asignar_tecnico, views.cerrar_orden):
                with self.subTest(vista=vista.__name__), self.assertRaises(PermissionDenied):
                    vista(self.solicitud())

    def test_supervisor_no_cierra(self):
        with patch.object(views, '_obtener_rol', return_value='Supervisor'):
            with self.assertRaises(PermissionDenied):
                views.cerrar_orden(self.solicitud())

    def test_tecnico_no_ve_reportes(self):
        with patch.object(views, '_obtener_rol', return_value='Tecnico'):
            with self.assertRaises(PermissionDenied):
                views.reportes(self.solicitud())

    def test_consumos_agrupados_y_usuario_del_servidor(self):
        req = self.solicitud({'id_orden': '4', 'diagnostico': 'Falla', 'nota_tecnica': 'Cambio',
                              'id_repuesto': '3', 'cantidad_usada': '1', 'id_repuesto2': '1', 'cantidad_usada2': '2',
                              'id_repuesto3': '3', 'cantidad_usada3': '2', 'rol': 'Administrador', 'usuario': 'otro'})
        with patch.object(views, '_obtener_rol', return_value='Tecnico'), \
             patch.object(views, 'connection', MagicMock()), \
             patch.object(views, '_ejecutar_sp_transaccional', return_value=(True, None)) as ejecutar:
            self.assertEqual(views.cerrar_orden(req).status_code, 302)
            self.assertEqual(ejecutar.call_args.args[2], [4, 'Falla', 'Cambio', 1, 2, 'Tecnico', 'carlos.mendoza@planta.com', 3, 3, None, None])

    def test_cantidad_invalida_no_llega_sql(self):
        req = self.solicitud({'id_orden': '4', 'diagnostico': 'Falla', 'nota_tecnica': 'Cambio', 'id_repuesto': '1', 'cantidad_usada': '-2'})
        with patch.object(views, '_obtener_rol', return_value='Tecnico'), \
             patch.object(views, 'connection', MagicMock()) as conexion:
            self.assertEqual(views.cerrar_orden(req).status_code, 302)
            conexion.cursor.assert_not_called()

    def test_resultados_sql_sin_filas(self):
        cursor = MagicMock()
        cursor.description = None
        cursor.nextset.side_effect = [True, False]
        self.assertEqual(views._ejecutar_sp_transaccional(cursor, 'EXEC AbrirOrden %s', [1]), (True, None))

    def test_resultado_sql_error(self):
        cursor = MagicMock()
        cursor.description = [('Error',)]
        cursor.fetchone.return_value = ('Existencia insuficiente',)
        cursor.nextset.return_value = False
        self.assertEqual(views._ejecutar_sp_transaccional(cursor, 'EXEC CerrarOrdenConIntervencion', []), (False, 'Existencia insuficiente'))
