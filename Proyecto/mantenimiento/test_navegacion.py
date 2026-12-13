from types import SimpleNamespace
from unittest.mock import patch
from django.test import SimpleTestCase, RequestFactory
from django.urls import resolve, reverse
from django.template.loader import get_template
from . import views


class NavegacionTest(SimpleTestCase):
    def setUp(self):
        self.factory = RequestFactory()

    def test_rutas_independientes(self):
        for nombre, ruta in (('dashboard', '/'), ('ordenes', '/ordenes/'),
                             ('equipos', '/equipos/'), ('inventario', '/inventario/'),
                             ('reportes', '/reportes/'), ('administracion', '/administracion/')):
            with self.subTest(nombre=nombre):
                self.assertEqual(reverse(nombre), ruta)
                self.assertEqual(resolve(ruta).url_name, nombre)

    def test_plantillas_independientes(self):
        contexto = {'rol': 'Administrador', 'ordenes': [], 'equipos': [], 'repuestos': [], 'tecnicos': [], 'resumen': {}}
        for nombre, contenido, excluido in (
                ('dashboard', 'Resumen de mantenimiento', 'name="id_equipo"'),
                ('ordenes', 'name="id_equipo"', 'id="panel-inventario"'),
                ('equipos', 'Estado de equipos', 'name="id_equipo"'),
                ('inventario', 'Disponibilidad actual de materiales', 'name="id_equipo"')):
            with self.subTest(nombre=nombre):
                req = self.factory.get(reverse(nombre))
                req.user = SimpleNamespace(is_authenticated=True, username='admin', email='admin@test.invalid')
                req.resolver_match = resolve(req.path)
                html = get_template('mantenimiento/' + nombre + '.html').render(contexto, req)
                self.assertIn(contenido, html)
                self.assertNotIn(excluido, html)
                self.assertIn('aria-current="page"', html)
                self.assertIn('href="/ordenes/"', html)
                self.assertIn('href="/inventario/"', html)

    def test_invitado_sin_datos(self):
        for nombre in ('ordenes', 'equipos', 'inventario'):
            req = self.factory.get(reverse(nombre))
            req.resolver_match = resolve(req.path)
            req.user = SimpleNamespace(is_authenticated=True, username='invitado', email='')
            html = get_template('mantenimiento/' + nombre + '.html').render({'rol': 'Invitado'}, req)
            self.assertIn('no tiene acceso a los datos', html)
            self.assertNotIn('<table', html)
            self.assertNotIn('href="/administracion/"', html)

    def test_vistas_usan_plantilla_propia(self):
        for nombre in ('ordenes', 'equipos', 'inventario'):
            req = self.factory.get(reverse(nombre))
            req.user = SimpleNamespace(is_authenticated=True)
            with patch.object(views, '_contexto_operativo', return_value={'rol': 'Tecnico'}), patch.object(views, 'render') as render:
                getattr(views, nombre)(req)
                self.assertEqual(render.call_args.args[1], 'mantenimiento/' + nombre + '.html')
