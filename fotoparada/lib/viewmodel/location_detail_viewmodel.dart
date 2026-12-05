import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/foto_model.dart';
import '../services/photo_service.dart';

/// Define cómo se están ordenando las fotos actualmente.
enum ModoOrdenamiento { recientes, populares }

class LocationDetailViewModel extends ChangeNotifier {
  LocationDetailViewModel({
    required this.nombreLugar,
    this.latitud,
    this.longitud,
    this.radioMetros = 500.0, // Radio de 500 metros alrededor del punto
    PhotoService? photoService,
  }) : _photoService = photoService ?? PhotoService() {
    _cargarFotos();
  }

  final String nombreLugar;
  final double? latitud;
  final double? longitud;
  final double radioMetros;
  final PhotoService _photoService;

  StreamSubscription<List<Foto>>? _fotosSubscription;

  // Estado
  List<Foto> _fotos = [];
  List<Foto> get fotos => _fotos;

  bool _isLoading = true;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  ModoOrdenamiento _modoActual = ModoOrdenamiento.recientes;
  ModoOrdenamiento get modoActual => _modoActual;

  /// Cambia entre ver las más recientes o las más populares
  void cambiarModoOrdenamiento(ModoOrdenamiento nuevoModo) {
    if (_modoActual == nuevoModo) return;
    
    _modoActual = nuevoModo;
    _cargarFotos();
  }

  void _cargarFotos() {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    _fotosSubscription?.cancel();

    Stream<List<Foto>> stream;

    // Si tenemos coordenadas GPS, filtramos dinámicamente por distancia (cercanía)
    if (latitud != null && longitud != null) {
      stream = _photoService.obtenerFotosPorCercania(
        latitud: latitud!,
        longitud: longitud!,
        radioMetros: radioMetros,
      );
    } else {
      // Si no hay coordenadas, filtramos por nombre del lugar
      if (_modoActual == ModoOrdenamiento.recientes) {
        stream = _photoService.obtenerFotosPorLugarRecientes(nombreLugar);
      } else {
        stream = _photoService.obtenerFotosPorLugarPopulares(nombreLugar);
      }
    }

    _fotosSubscription = stream.listen(
      (fotosLlegadas) {
        // Ordenamos en memoria según el filtro seleccionado
        if (_modoActual == ModoOrdenamiento.recientes) {
          fotosLlegadas.sort((a, b) => b.fechaSubida.compareTo(a.fechaSubida));
        } else {
          fotosLlegadas.sort((a, b) => b.likes.compareTo(a.likes));
        }

        _fotos = fotosLlegadas;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = error.toString();
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  @override
  void dispose() {
    _fotosSubscription?.cancel();
    super.dispose();
  }
}
