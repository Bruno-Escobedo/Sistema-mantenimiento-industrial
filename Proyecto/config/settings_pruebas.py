# Solo pruebas de Django sin SQL Server. No usar para ejecutar el proyecto real.
from .settings import *
DATABASES = {'default': {'ENGINE': 'django.db.backends.sqlite3', 'NAME': ':memory:'}}
