from django.urls import path
from . import views
from .administracion import administracion

urlpatterns = [
    path('administracion/', administracion, name='administracion'),
    path('', views.dashboard, name='dashboard'),
    path('ordenes/', views.ordenes, name='ordenes'),
    path('equipos/', views.equipos, name='equipos'),
    path('inventario/', views.inventario, name='inventario'),
    path('abrir/', views.abrir_orden, name='abrir_orden'),
    path('asignar/', views.asignar_tecnico, name='asignar_tecnico'),
    path('cerrar/', views.cerrar_orden, name='cerrar_orden'),
    path('intervencion/<int:id_orden>/', views.ver_intervencion, name='ver_intervencion'),
    path('reportes/', views.reportes, name='reportes'),
]