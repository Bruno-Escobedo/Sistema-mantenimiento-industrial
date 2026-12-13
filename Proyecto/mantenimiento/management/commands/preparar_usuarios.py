from getpass import getpass
from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group, Permission
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError


class Command(BaseCommand):
    help = 'Crea los grupos y, con --demo, las cuentas de prueba (contraseñas elegidas por ti).'

    def add_arguments(self, parser):
        parser.add_argument('--demo', action='store_true')

    def handle(self, *args, **options):
        grupos = {nombre: Group.objects.get_or_create(name=nombre)[0]
                  for nombre in ('Administrador', 'Supervisor', 'Tecnico')}
        grupos['Administrador'].permissions.add(*Permission.objects.filter(
            content_type__app_label='auth', content_type__model__in=('user', 'group')))
        self.stdout.write(self.style.SUCCESS('Grupos listos.'))
        if not options['demo']:
            return
        User = get_user_model()
        cuentas = [('supervisor', 'supervisor@planta.com', 'Supervisor'),
                   ('carlos', 'carlos.mendoza@planta.com', 'Tecnico'),
                   ('laura', 'laura.gomez@planta.com', 'Tecnico'),
                   ('invitado', 'invitado@planta.com', None)]
        for nombre, correo, rol in cuentas:
            if User.objects.filter(username=nombre).exists():
                self.stdout.write(f'{nombre}: ya existe, no se modificó.')
                continue
            usuario = User(username=nombre, email=correo)
            clave = getpass(f'Contraseña nueva para {nombre}: ')
            if clave != getpass('Confirma contraseña: '):
                raise CommandError('Las contraseñas no coinciden. Ejecuta otra vez el comando.')
            try:
                validate_password(clave, usuario)
            except ValidationError as exc:
                raise CommandError(' '.join(exc.messages))
            usuario.set_password(clave)
            usuario.save()
            if rol:
                usuario.groups.add(grupos[rol])
            self.stdout.write(self.style.SUCCESS(f'{nombre}: creada.'))
