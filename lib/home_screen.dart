import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'model_photo.dart';
import 'supabase_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final SupabaseService _supabaseService = SupabaseService();
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();
  List<PhotoModel> _photos = [];
  bool _isLoading = false;
  bool _isUploading = false;
  DateTime? _filterStart;
  DateTime? _filterEnd;

  @override
  void initState() {
    super.initState();
    _loadPhotos();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPhotos() async {
    setState(() => _isLoading = true);
    try {
      final photos = await _supabaseService.getPhotos();
      setState(() => _photos = photos);
    } catch (e) {
      _showSnackBar('Error al cargar fotos: $e', isError: true);
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _searchPhotos(String query) async {
    if (query.isEmpty) {
      _loadPhotos();
      return;
    }
    setState(() => _isLoading = true);
    try {
      final photos = await _supabaseService.searchPhotos(query);
      setState(() => _photos = photos);
    } catch (e) {
      _showSnackBar('Error al buscar: $e', isError: true);
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _pickDateRange() async {
    final DateTimeRange? range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _filterStart != null && _filterEnd != null
          ? DateTimeRange(start: _filterStart!, end: _filterEnd!)
          : null,
    );

    if (range != null) {
      setState(() {
        _filterStart = range.start;
        _filterEnd = range.end.add(const Duration(hours: 23, minutes: 59));
      });
      setState(() => _isLoading = true);
      try {
        final photos = await _supabaseService.filterByDate(_filterStart!, _filterEnd!);
        setState(() => _photos = photos);
      } catch (e) {
        _showSnackBar('Error al filtrar: $e', isError: true);
      } finally {
        setState(() => _isLoading = false);
      }
    }
  }

  void _clearFilters() {
    setState(() {
      _filterStart = null;
      _filterEnd = null;
      _searchController.clear();
    });
    _loadPhotos();
  }

  Future<void> _takePhoto() async {
    var status = await Permission.camera.status;
    if (!status.isGranted) {
      status = await Permission.camera.request();
      if (!status.isGranted) {
        _showSnackBar('Permiso de cámara denegado', isError: true);
        return;
      }
    }
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 100,
        requestFullMetadata: true,
      );
      if (photo != null) await _uploadPhoto(File(photo.path));
    } catch (e) {
      _showSnackBar('Error al tomar foto: $e', isError: true);
    }
  }

  Future<void> _pickFromGallery() async {
    PermissionStatus status;
    if (Platform.isAndroid) {
      final androidStatus = await Permission.photos.status;
      if (androidStatus.isPermanentlyDenied) {
        _showSnackBar('Permiso denegado permanentemente. Actívalo en Ajustes.', isError: true);
        await openAppSettings();
        return;
      }
      status = await Permission.photos.request();
      if (!status.isGranted) {
        status = await Permission.storage.request();
      }
    } else {
      status = await Permission.photos.request();
    }

    if (!status.isGranted) {
      _showSnackBar('Permiso de galería necesario para seleccionar fotos.', isError: true);
      return;
    }

    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );
      if (photo != null) await _uploadPhoto(File(photo.path));
    } catch (e) {
      _showSnackBar('Error al seleccionar foto: $e', isError: true);
    }
  }

  Future<void> _uploadPhoto(File imageFile) async {
    final TextEditingController descriptionController = TextEditingController();
    final bool? shouldUpload = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Agregar Descripción'),
        content: TextField(
          controller: descriptionController,
          decoration: const InputDecoration(
            hintText: 'Descripción opcional',
            border: OutlineInputBorder(),
          ),
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Subir'),
          ),
        ],
      ),
    );

    if (shouldUpload == true) {
      setState(() => _isUploading = true);
      try {
        await _supabaseService.uploadImage(
          imageFile,
          descriptionController.text.isEmpty ? null : descriptionController.text,
        );
        _showSnackBar('Foto subida exitosamente');
        await _loadPhotos();
      } catch (e) {
        _showSnackBar('Error al subir foto: $e', isError: true);
      } finally {
        setState(() => _isUploading = false);
      }
    }
  }

  Future<void> _deletePhoto(PhotoModel photo) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar Foto'),
        content: const Text('¿Estás seguro de que deseas eliminar esta foto?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _supabaseService.deletePhoto(photo.id, photo.url);
        _showSnackBar('Foto eliminada');
        await _loadPhotos();
      } catch (e) {
        _showSnackBar('Error al eliminar foto: $e', isError: true);
      }
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : Colors.green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Supabase Camera'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadPhotos,
          ),
        ],
      ),
      body: Column(
        children: [
          // Botones cámara y galería
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton.icon(
                  onPressed: _isUploading ? null : _takePhoto,
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Cámara'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _isUploading ? null : _pickFromGallery,
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Galería'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  ),
                ),
              ],
            ),
          ),

          // Barra de búsqueda
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Buscar por descripción...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _loadPhotos();
                        },
                      )
                    : null,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onChanged: _searchPhotos,
            ),
          ),

          // Filtro por fecha
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDateRange,
                    icon: const Icon(Icons.date_range),
                    label: Text(
                      _filterStart != null && _filterEnd != null
                          ? '${_filterStart!.day}/${_filterStart!.month}/${_filterStart!.year} - ${_filterEnd!.day}/${_filterEnd!.month}/${_filterEnd!.year}'
                          : 'Filtrar por fecha',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (_filterStart != null)
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.red),
                    onPressed: _clearFilters,
                    tooltip: 'Limpiar filtros',
                  ),
              ],
            ),
          ),

          // Total de fotos
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${_photos.length} foto${_photos.length != 1 ? 's' : ''} encontrada${_photos.length != 1 ? 's' : ''}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          ),

          if (_isUploading) const LinearProgressIndicator(),

          // Grid de fotos
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _photos.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.photo_library_outlined, size: 64),
                            SizedBox(height: 16),
                            Text('No hay fotos aún', style: TextStyle(fontSize: 18)),
                          ],
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.all(8),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 0.75,
                        ),
                        itemCount: _photos.length,
                        itemBuilder: (context, index) => _buildPhotoCard(_photos[index]),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoCard(PhotoModel photo) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CachedNetworkImage(
            imageUrl: photo.url,
            fit: BoxFit.cover,
            placeholder: (context, url) => const Center(child: CircularProgressIndicator()),
            errorWidget: (context, url, error) => const Icon(Icons.error),
          ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black.withOpacity(0.7)],
              ),
            ),
          ),
          if (photo.description != null)
            Positioned(
              bottom: 40,
              left: 8,
              right: 8,
              child: Text(
                photo.description!,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          Positioned(
            bottom: 8,
            left: 8,
            child: Text(
              '${photo.createdAt.day}/${photo.createdAt.month}/${photo.createdAt.year}',
              style: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              icon: const Icon(Icons.delete, color: Colors.white),
              style: IconButton.styleFrom(backgroundColor: Colors.black54),
              onPressed: () => _deletePhoto(photo),
            ),
          ),
        ],
      ),
    );
  }
}