import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

import '../models/foto_model.dart';
import 'imagen_compresor.dart';
import 'imgbb_service.dart';

class PhotoException implements Exception {
  const PhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PhotoService {
  PhotoService({
    FirebaseFirestore? firestore,
    ImagenCompresor? compresor,
    ImgbbService? imgbb,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _compresor = compresor ?? ImagenCompresor(),
        _imgbb = imgbb ?? ImgbbService();

  final FirebaseFirestore _firestore;
  final ImagenCompresor _compresor;
  final ImgbbService _imgbb;

  CollectionReference<Map<String, dynamic>> get _fotos =>
      _firestore.collection('fotos');

  /// Comprime [archivo], lo sube a ImgBB y guarda sus URLs en un documento
  /// nuevo de "fotos". Si la subida falla no se crea el documento.
  Future<Foto> subirFoto({
    required File archivo,
    required String uid,
    required String titulo,
    required String descripcion,
    required CategoriaFoto categoria,
    required double latitud,
    required double longitud,
    required String nombreLugar,
    required DateTime fechaToma,
    required PrivacidadFoto privacidad,
  }) async {
    // Antes de comprimir, para no hacer esperar en vano si falta la clave.
    if (!_imgbb.tieneClave) {
      throw const PhotoException(mensajeFaltaClaveImgbb);
    }

    final bytes = await _comprimir(archivo);
    final subida = await _imgbb.subirImagen(bytes);
    final documento = _fotos.doc();

    final foto = Foto(
      id: documento.id,
      uid: uid,
      urlImagen: subida.url,
      urlMiniatura: subida.urlMiniatura,
      urlEliminar: subida.urlEliminar,
      titulo: titulo,
      descripcion: descripcion,
      categoria: categoria,
      latitud: latitud,
      longitud: longitud,
      nombreLugar: nombreLugar,
      fechaToma: fechaToma,
      fechaSubida: DateTime.now(),
      privacidad: privacidad,
    );

    try {
      await documento.set({
        ...foto.toMap(),
        // La hora del servidor evita que el reloj del teléfono altere el orden.
        'fechaSubida': FieldValue.serverTimestamp(),
      });
      return foto;
    } on FirebaseException catch (e) {
      throw PhotoException(_mapError(e));
    }
  }

  Stream<List<Foto>> obtenerMisFotos(String uid) {
    return _escuchar(
      _fotos.where('uid', isEqualTo: uid),
    );
  }

  Stream<List<Foto>> obtenerFotosPublicas({int limite = 30}) {
    return _escuchar(
      _fotos
          .where('privacidad', isEqualTo: PrivacidadFoto.publica.name)
          .limit(limite),
    );
  }

  /// Guarda solo [campos] (ver [Foto.camposCambiados]) para no pisar cambios
  /// concurrentes en el resto del documento, como los likes.
  Future<void> actualizarFoto(String id, Map<String, dynamic> campos) async {
    if (campos.isEmpty) return;

    try {
      await _fotos.doc(id).update(campos);
    } on FirebaseException catch (e) {
      throw PhotoException(_mapError(e));
    }
  }

  /// Borra solo el documento. La imagen sigue en ImgBB, que no permite
  /// borrarla por API: se puede quitar a mano desde [Foto.urlEliminar].
  Future<void> eliminarFoto(Foto foto) async {
    try {
      await _fotos.doc(foto.id).delete();
    } on FirebaseException catch (e) {
      throw PhotoException(_mapError(e));
    }
  }

  Future<Uint8List> _comprimir(File archivo) async {
    final Uint8List bytes;
    try {
      bytes = await archivo.readAsBytes();
    } on FileSystemException {
      throw const PhotoException('No se pudo leer la imagen.');
    }

    try {
      return await _compresor.comprimir(bytes);
    } on ImagenNoValidaException catch (e) {
      throw PhotoException(e.message);
    }
  }

  Stream<List<Foto>> _escuchar(Query<Map<String, dynamic>> consulta) {
    return consulta
        .orderBy('fechaSubida', descending: true)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(Foto.fromFirestore).toList())
        .handleError((Object error) {
      if (error is FirebaseException) {
        throw PhotoException(_mapError(error));
      }
      throw error;
    });

  }

  // Detalle 
  Future<Foto?> obtenerPorId(String id) async {
    try {
      final doc = await _fotos.doc(id).get();
      return doc.exists ? Foto.fromFirestore(doc) : null;
    } on FirebaseException catch (e) {
      throw PhotoException(_mapError(e));
    }
  }

// Por categoría (reutiliza _escuchar)
  Stream<List<Foto>> obtenerFotosPublicasPorCategoria(
      CategoriaFoto categoria, {
        int limite = 30,
      }) {
    return _escuchar(
      _fotos
          .where('privacidad', isEqualTo: PrivacidadFoto.publica.name)
          .where('categoria', isEqualTo: categoria.name)
          .limit(limite),
    );
  }

  // =========================================================================
  // Consultas por Ubicación y Cercanía GPS
  // =========================================================================

  /// Retorna un stream de fotos públicas que se encuentren dentro de un radio de
  /// [radioMetros] (por defecto 500m) respecto a las coordenadas [latitud] y [longitud].
  Stream<List<Foto>> obtenerFotosPorCercania({
    required double latitud,
    required double longitud,
    double radioMetros = 500.0,
  }) {
    return _fotos
        .where('privacidad', isEqualTo: PrivacidadFoto.publica.name)
        .snapshots()
        .map((snapshot) {
      List<Foto> todas = snapshot.docs.map(Foto.fromFirestore).toList();
      // Filtramos las fotos calculando la distancia en metros entre coordenadas
      return todas.where((foto) {
        double distancia = Geolocator.distanceBetween(
          latitud,
          longitud,
          foto.latitud,
          foto.longitud,
        );
        return distancia <= radioMetros;
      }).toList();
    }).handleError((Object error) {
      if (error is FirebaseException) {
        throw PhotoException(_mapError(error));
      }
      throw error;
    });
  }

  /// Retorna un stream de fotos públicas filtradas por [nombreLugar],
  /// ordenadas por fecha de subida (más recientes primero).
  Stream<List<Foto>> obtenerFotosPorLugarRecientes(String nombreLugar, {int limite = 30}) {
    // Si queremos ordenar por fechaSubida desc localmente
    return _fotos
        .where('privacidad', isEqualTo: PrivacidadFoto.publica.name)
        .where('nombreLugar', isEqualTo: nombreLugar)
        .snapshots()
        .map((snapshot) {
          List<Foto> fotos = snapshot.docs.map(Foto.fromFirestore).toList();
          fotos.sort((a, b) => b.fechaSubida.compareTo(a.fechaSubida));
          // Aplicamos el límite en memoria
          return fotos.take(limite).toList();
        })
        .handleError((Object error) {
      if (error is FirebaseException) {
        throw PhotoException(_mapError(error));
      }
      throw error;
    });
  }

  /// Retorna un stream de fotos públicas filtradas por [nombreLugar],
  /// ordenadas por la cantidad de likes (mayor a menor).
  /// Lo ordenamos en el cliente para evitar errores de índices de Firestore.
  Stream<List<Foto>> obtenerFotosPorLugarPopulares(String nombreLugar, {int limite = 30}) {
    return _fotos
        .where('privacidad', isEqualTo: PrivacidadFoto.publica.name)
        .where('nombreLugar', isEqualTo: nombreLugar)
        // Quitamos el .limit() de Firebase para evitar requerimientos de índices
        .snapshots()
        .map((snapshot) {
          List<Foto> fotos = snapshot.docs.map(Foto.fromFirestore).toList();
          fotos.sort((a, b) => b.likes.compareTo(a.likes));
          // Aplicamos el límite en memoria
          return fotos.take(limite).toList();
        })
        .handleError((Object error) {
      if (error is FirebaseException) {
        throw PhotoException(_mapError(error));
      }
      throw error;
    });
  }

  String _mapError(FirebaseException e) {
    switch (e.code) {
      case 'permission-denied':
      case 'unauthenticated':
        return 'No tienes permiso para realizar esta acción.';
      case 'not-found':
        return 'La foto ya no existe.';
      case 'unavailable':
        return 'Sin conexión con el servidor. Intenta de nuevo.';
      case 'resource-exhausted':
        return 'Se superó el límite gratuito de Firebase por hoy.';
      case 'canceled':
        return 'La operación fue cancelada.';
      case 'failed-precondition':
        return 'Falta crear el índice de Firestore para esta consulta.';
      default:
        return 'Ocurrió un error inesperado. Intenta de nuevo.';
    }
  }
}
