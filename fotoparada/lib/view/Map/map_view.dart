import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:fotoparada/viewmodel/map_viewmodel.dart';
import 'package:latlong2/latlong.dart';
import '../location_detail_view.dart';

import '../../models/foto_model.dart';
import '../../routes/app_routes.dart';
import '../widgets/interaccion_widgets.dart';

class MapView extends StatefulWidget {
  const MapView({
    super.key,
    this.interactive = true,
    this.initialCenter,
    this.initialZoom = 13,
    required this.viewModel,
  });

  final MapViewModel viewModel;
  final bool interactive;
  final LatLng? initialCenter;
  final double initialZoom;

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  static const LatLng _initialCenter = LatLng(0, 0);
  static const double _focusZoom = 15;

  // Cada FlutterMap necesita su propio MapController; no se puede compartir.
  final MapController _mapController = MapController();
  bool _mapReady = false;
  LatLng? _lastCenter;

  @override
  void initState() {
    super.initState();
    widget.viewModel.addListener(_onViewModelChanged);
    
    if (widget.viewModel.currentPosition == null) {
      widget.viewModel.fetchCurrentLocation();
    }
    widget.viewModel.startListeningToPhotos();
  }

  @override
  void dispose() {
    // El viewmodel es compartido: solo se quita el listener, no se libera.
    widget.viewModel.removeListener(_onViewModelChanged);
    _mapController.dispose();
    super.dispose();
  }

  void _onMapReady() {
    _mapReady = true;
    _onViewModelChanged();
  }

  void _onViewModelChanged() {
    final center = widget.viewModel.center;
    if (!_mapReady || center == null || center == _lastCenter) return;
    _lastCenter = center;
    _mapController.move(center, _focusZoom);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ListenableBuilder(
        listenable: widget.viewModel,
        builder: (context, _) {
          final pos = widget.viewModel.currentPosition;
          return FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter:
                  widget.initialCenter ??
                  widget.viewModel.center ??
                  _initialCenter,
              initialZoom: widget.initialZoom,
              minZoom: 3,
              maxZoom: 18,
              interactionOptions: InteractionOptions(
                flags: widget.interactive
                    ? InteractiveFlag.all
                    : InteractiveFlag.none,
              ),
              onMapReady: _onMapReady,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.fotoparada',
              ),
              MarkerLayer(
                markers: [
                  for (final punto in widget.viewModel.puntosInteres)
                    Marker(
                      point: punto.centro,
                      width: 44,
                      height: 44,
                      child: punto.cantidad == 1
                          ? _MarcadorFoto(foto: punto.fotos.first)
                          : _MarcadorGrupo(punto: punto),
                    ),
                  if (pos != null)
                    Marker(
                      point: LatLng(pos.latitude, pos.longitude),
                      width: 40,
                      height: 40,
                      child: GestureDetector(
                        onTap: () => Navigator.pushNamed(
                          context,
                          AppRoutes.locationDetail,
                          arguments: LocationDetailArgs(
                            nombreLugar: 'Cerca de ti',
                            latitud: pos.latitude,
                            longitud: pos.longitude,
                          ),
                        ),
                        child: const Icon(
                          Icons.location_on,
                          color: Colors.blue,
                          size: 40,
                        ),
                      ),
                    ),
                ],
              ),
              const RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap contributors'),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Marcador de una foto pública: un círculo azul con el ícono de su categoría.
/// Al tocarlo se abre la foto.
class _MarcadorFoto extends StatelessWidget {
  const _MarcadorFoto({required this.foto});

  final Foto foto;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.pushNamed(
        context,
        AppRoutes.locationDetail,
        arguments: LocationDetailArgs(
          nombreLugar: foto.nombreLugar.isNotEmpty ? foto.nombreLugar : foto.titulo,
          latitud: foto.latitud,
          longitud: foto.longitud,
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.blue, width: 2),
        ),
        child: Icon(
          iconoCategoria(foto.categoria),
          color: Colors.blue,
          size: 18,
        ),
      ),
    );
  }
}

/// Marcador de varias fotos en el mismo lugar: muestra cuántas son y, al
/// tocarlo, abre la vista del lugar o la lista para elegir una.
class _MarcadorGrupo extends StatelessWidget {
  const _MarcadorGrupo({required this.punto});

  final PuntoInteres punto;

  void _abrirLista(BuildContext context) {
    final lugar = punto.fotos.first.nombreLugar;
    Navigator.pushNamed(
      context,
      AppRoutes.locationDetail,
      arguments: LocationDetailArgs(
        nombreLugar: lugar.isNotEmpty ? lugar : 'Lugar cercano',
        latitud: punto.centro.latitude,
        longitud: punto.centro.longitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _abrirLista(context),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.blue,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: const SizedBox.square(
              dimension: 36,
              child: Icon(Icons.photo_library, color: Colors.white, size: 18),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(
                '${punto.cantidad}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
