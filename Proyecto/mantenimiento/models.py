from django.db import models
from django.core.validators import MinValueValidator


class Area(models.Model):
    id_area = models.IntegerField(primary_key=True, db_column='IdArea', validators=[MinValueValidator(1)])
    nombre = models.CharField(max_length=80, db_column='Nombre', unique=True)

    class Meta:
        managed = False
        db_table = 'Areas'

    def __str__(self):
        return self.nombre


class Equipo(models.Model):
    id_equipo = models.IntegerField(primary_key=True, db_column='IdEquipo', validators=[MinValueValidator(1)])
    id_area = models.ForeignKey(Area, on_delete=models.DO_NOTHING, db_column='IdArea')
    codigo = models.CharField(max_length=20, db_column='Codigo', unique=True)
    estado = models.CharField(max_length=20, db_column='Estado', choices=[(x, x) for x in ('Operativo', 'En Mantenimiento', 'Fuera de Servicio')])

    class Meta:
        managed = False
        db_table = 'Equipos'

    def __str__(self):
        return f"{self.codigo} ({self.estado})"


class Tecnico(models.Model):
    id_tecnico = models.IntegerField(primary_key=True, db_column='IdTecnico', validators=[MinValueValidator(1)])
    nombre = models.CharField(max_length=100, db_column='Nombre')
    correo = models.EmailField(max_length=150, db_column='Correo', unique=True)
    activo = models.BooleanField(db_column='Activo')

    class Meta:
        managed = False
        db_table = 'Tecnicos'

    def __str__(self):
        return self.nombre


class Orden(models.Model):
    id_orden = models.AutoField(primary_key=True, db_column='IdOrden')
    folio = models.BigIntegerField(db_column='Folio', unique=True)
    id_equipo = models.ForeignKey(Equipo, on_delete=models.DO_NOTHING, db_column='IdEquipo')
    id_tecnico = models.ForeignKey(
        Tecnico, on_delete=models.DO_NOTHING, db_column='IdTecnico', blank=True, null=True
    )
    apertura = models.DateTimeField(db_column='Apertura')
    estado = models.CharField(max_length=20, db_column='Estado')
    prioridad = models.IntegerField(db_column='Prioridad')

    class Meta:
        managed = False
        db_table = 'Ordenes'

    def __str__(self):
        return f"Folio {self.folio}"


class Repuesto(models.Model):
    id_repuesto = models.IntegerField(primary_key=True, db_column='IdRepuesto', validators=[MinValueValidator(1)])
    sku = models.CharField(max_length=30, db_column='SKU', unique=True)
    existencia = models.IntegerField(db_column='Existencia', validators=[MinValueValidator(0)])

    class Meta:
        managed = False
        db_table = 'Repuestos'

    def __str__(self):
        return f"{self.sku} (Existencia: {self.existencia})"