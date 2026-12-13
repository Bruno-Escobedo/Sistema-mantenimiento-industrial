from django.test import TransactionTestCase, Client
from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group
from django.db import connection
from unittest.mock import patch
from unittest import skipUnless
from .models import Area, Equipo, Tecnico, Repuesto

User = get_user_model()

@skipUnless(connection.vendor == "sqlite", "Ejecutar solo con config.settings_pruebas (SQLite).")
class AdministracionIntegradaTest(TransactionTestCase):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        with connection.schema_editor() as editor:
            for modelo in (Area, Equipo, Tecnico, Repuesto):
                editor.create_model(modelo)

    @classmethod
    def tearDownClass(cls):
        with connection.schema_editor() as editor:
            for modelo in (Repuesto, Tecnico, Equipo, Area):
                editor.delete_model(modelo)
        super().tearDownClass()

    def setUp(self):
        self.admin = User.objects.create_superuser('principal', 'principal@planta.test', 'ExampleStrong!295')
        self.client.force_login(self.admin)

    def datos(self, rol='Tecnico'):
        return {'accion':'crear_usuario','cuenta-username':'pruebanueva','cuenta-first_name':'Ana','cuenta-last_name':'Rojas','cuenta-email':'ana@planta.test','cuenta-rol':rol,'cuenta-id_tecnico':'947','cuenta-clave':'Strong!Example295','cuenta-confirmacion':'Strong!Example295'}

    def test_crea_tecnico_y_cuenta(self):
        resp = self.client.post('/administracion/?seccion=usuarios', self.datos(), follow=True)
        self.assertContains(resp, 'Usuario creado y rol asignado correctamente.')
        u=User.objects.get(username='pruebanueva')
        self.assertTrue(u.check_password('Strong!Example295'))
        self.assertTrue(u.groups.filter(name='Tecnico').exists())
        self.assertEqual(Tecnico.objects.get(pk=947).correo, u.email)
        Tecnico.objects.filter(pk=947).delete()

    def test_no_administrador_acceso_denegado(self):
        u = User.objects.create_user('otro')
        u.groups.add(Group.objects.get_or_create(name='Supervisor')[0])
        self.client.force_login(u)
        self.assertEqual(self.client.get('/administracion/').status_code,403)
        self.assertEqual(self.client.post('/administracion/',self.datos()).status_code,403)

    def test_admin_secundario_no_puede_crear_admin_ni_editar_superusuario(self):
        u=User.objects.create_user('secundario',is_staff=True)
        u.groups.add(Group.objects.get_or_create(name='Administrador')[0])
        self.client.force_login(u)
        self.assertEqual(self.client.get('/administracion/').status_code,200)
        self.assertEqual(self.client.get('/administracion/?editar='+str(self.admin.pk)).status_code,403)
        self.client.post('/administracion/',self.datos('Administrador'))
        self.assertFalse(User.objects.filter(username='pruebanueva').exists())
        self.assertEqual(self.client.get('/admin/').status_code,302)

    def test_catalogo_y_reabastecimiento(self):
        with patch('mantenimiento.administracion.registrar_actor_repuesto') as audit:
            response=self.client.post('/administracion/?seccion=repuestos',{'accion':'crear_catalogo','alta-id_repuesto':'947','alta-sku':'TEST-947','alta-existencia':'3'},follow=True)
            self.assertContains(response,'Registro agregado correctamente.')
            response=self.client.post('/administracion/?seccion=repuestos&editar=947',{'accion':'reabastecer','registro_id':'947','stock-cantidad':'5'},follow=True)
            self.assertContains(response,'Existencia incrementada correctamente.')
            self.assertEqual(Repuesto.objects.get(pk=947).existencia,8)
            self.assertEqual(audit.call_count,2)
            Repuesto.objects.filter(pk=947).delete()

    def test_csrf_se_requiere(self):
        c=Client(enforce_csrf_checks=True)
        c.force_login(self.admin)
        self.assertEqual(c.post('/administracion/',self.datos()).status_code,403)

    def test_cambiar_rol_y_contrasena(self):
        u=User.objects.create_user('gestionable', email='gestionable@planta.test')
        p=f'/administracion/?seccion=usuarios&editar={u.pk}'
        r=self.client.post(p,{'accion':'rol','usuario_id':u.pk,'rol-rol':'Supervisor'},follow=True)
        self.assertContains(r,'Cuenta actualizada correctamente.')
        self.assertTrue(u.groups.filter(name='Supervisor').exists())
        r=self.client.post(p,{'accion':'clave','usuario_id':u.pk,'clave-clave':'OtherExample!925','clave-confirmacion':'OtherExample!925'},follow=True)
        self.assertContains(r,'Cuenta actualizada correctamente.')
        u.refresh_from_db();self.assertTrue(u.check_password('OtherExample!925'))
        self.client.post(p,{'accion':'estado','usuario_id':u.pk})
        u.refresh_from_db();self.assertFalse(u.is_active)
