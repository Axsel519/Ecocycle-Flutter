import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:js_interop';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:web/web.dart' as web;

import '../core/app_colors.dart';
import '../widgets/custom_header.dart';

typedef ScanItemMap = Map<String, dynamic>;

const String _kAiPredictUrl = 'http://localhost:8001/predict';

class ScanScreen extends StatefulWidget {
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;
  final void Function(ScanItemMap scannedPayload)? onSchedulePickupWithItem;
  final VoidCallback? onNavigateToPickup;

  const ScanScreen({
    super.key,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
    this.onSchedulePickupWithItem,
    this.onNavigateToPickup,
  });

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen>
    with SingleTickerProviderStateMixin {
  static const List<ScanItemMap> _recyclableClasses = [
    {
      'pickupId': 'plastic',
      'type': 'Plastic Bottle (PET)',
      'category': 'Plastic',
      'unitLabel': 'piece',
      'unitPriceEgp': 0.2,
      'pointsPerUnit': 2.0,
      'tip':
          'Empty liquids, crush the bottle to save space, and keep the cap on.',
    },
    {
      'pickupId': 'cans',
      'type': 'Aluminum Soda Can',
      'category': 'Metal & Cans',
      'unitLabel': 'can',
      'unitPriceEgp': 0.25,
      'pointsPerUnit': 2.5,
      'tip': 'Rinse briefly with water and avoid crushing if barcode scanning is needed.',
    },
    {
      'pickupId': 'Cardboard',
      'type': 'Corrugated Cardboard Box',
      'category': 'Cardboard',
      'unitLabel': 'kg',
      'unitPriceEgp': 1.2,
      'pointsPerUnit': 12.0,
      'tip': 'Flatten boxes completely and keep them away from water or food grease.',
    },
    {
      'pickupId': 'paper',
      'type': 'Office & Notebook Paper',
      'category': 'Paper',
      'unitLabel': 'sheet',
      'unitPriceEgp': 0.02,
      'pointsPerUnit': 0.2,
      'tip':
          'Bundle dry sheets together; remove plastic covers or metal spirals.',
    },
  ];

  final List<XFile> _imageFiles = [];
  bool _isScanning = false;

  /// قائمة الأصناف المصنفة المجمعة
  List<ScanItemMap> _detectedItems = [];
  List<ScanItemMap> _scanHistory = [];
  String? _errorMsg;

  late final AnimationController _scanLineController;

  @override
  void initState() {
    super.initState();
    _scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _scanLineController.dispose();
    super.dispose();
  }

  bool _isValidImage(XFile file) {
    final nameLower = file.name.toLowerCase();
    return nameLower.endsWith('.png') ||
        nameLower.endsWith('.jpg') ||
        nameLower.endsWith('.jpeg') ||
        nameLower.endsWith('.webp') ||
        file.mimeType?.startsWith('image/') == true ||
        file.mimeType == null;
  }

  String _resolveMimeType(XFile file) {
    if (file.mimeType != null &&
        (file.mimeType == 'image/jpeg' ||
            file.mimeType == 'image/png' ||
            file.mimeType == 'image/webp')) {
      return file.mimeType!;
    }
    final lower = file.name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  String _resolveSafeFileName(XFile file, String mimeType) {
    if (file.name.isNotEmpty) {
      final lower = file.name.toLowerCase();
      if (lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png') ||
          lower.endsWith('.webp')) {
        return file.name;
      }
    }
    if (mimeType == 'image/png') return 'scan.png';
    if (mimeType == 'image/webp') return 'scan.webp';
    return 'scan.jpg';
  }

  Future<void> _pickMultipleFromGallery() async {
    try {
      final picker = ImagePicker();
      final pickedList = await picker.pickMultiImage();
      if (pickedList.isEmpty) return;

      final validFiles = pickedList.where(_isValidImage).toList();
      if (validFiles.isEmpty) {
        if (!mounted) return;
        setState(() {
          _errorMsg = 'Please select valid image files (PNG, JPG, or WEBP).';
        });
        return;
      }

      if (!mounted) return;
      setState(() {
        _errorMsg = null;
        _imageFiles.addAll(validFiles);
        _detectedItems = [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMsg = 'Unable to access gallery images. Please try again.';
      });
    }
  }

  Future<void> _pickFromCamera() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.camera);
      if (picked == null) return;

      if (!_isValidImage(picked)) {
        if (!mounted) return;
        setState(() {
          _errorMsg = 'Please capture a valid image file (PNG, JPG, or WEBP).';
        });
        return;
      }

      if (!mounted) return;
      setState(() {
        _errorMsg = null;
        _imageFiles.add(picked);
        _detectedItems = [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMsg = 'Unable to access camera. Please try again.';
      });
    }
  }

  void _removeImageAt(int index) {
    if (_isScanning) return;
    setState(() {
      _imageFiles.removeAt(index);
      _detectedItems = [];
    });
  }

  ScanItemMap? _mapApiPredictionToClass(Map<String, dynamic> data) {
    final candidates = <String>[];
    if (data['predicted_class'] != null) {
      candidates.add(data['predicted_class'].toString().toLowerCase().trim());
    }
    if (data['top_predictions'] is List) {
      for (final entry in (data['top_predictions'] as List)) {
        if (entry is Map && entry['class_name'] != null) {
          candidates.add(entry['class_name'].toString().toLowerCase().trim());
        }
      }
    }

    for (final label in candidates) {
      if (label == 'plastic') {
        return _recyclableClasses.firstWhere((c) => c['pickupId'] == 'plastic');
      }
      if (label == 'metal' || label == 'cans' || label == 'can') {
        return _recyclableClasses.firstWhere((c) => c['pickupId'] == 'cans');
      }
      if (label == 'cardboard') {
        return _recyclableClasses.firstWhere(
          (c) => c['pickupId'] == 'Cardboard',
        );
      }
      if (label == 'paper') {
        return _recyclableClasses.firstWhere((c) => c['pickupId'] == 'paper');
      }
    }
    return null;
  }

  Future<(int, String)> _uploadMultipartWeb(
    Uint8List bytes,
    String fileName,
    String mimeType,
  ) {
    final completer = Completer<(int, String)>();
    try {
      final formData = web.FormData();
      final blob = web.Blob(
        [bytes.toJS].toJS,
        web.BlobPropertyBag(type: mimeType),
      );
      formData.append('file', blob, fileName);

      final xhr = web.XMLHttpRequest();
      xhr.open('POST', _kAiPredictUrl);

      late final JSFunction onLoadEndFn;
      late final JSFunction onErrorFn;

      onLoadEndFn = ((web.Event _) {
        xhr.removeEventListener('loadend', onLoadEndFn);
        xhr.removeEventListener('error', onErrorFn);
        if (!completer.isCompleted) {
          completer.complete((xhr.status, xhr.responseText));
        }
      }).toJS;

      onErrorFn = ((web.Event _) {
        xhr.removeEventListener('loadend', onLoadEndFn);
        xhr.removeEventListener('error', onErrorFn);
        if (!completer.isCompleted) {
          completer.completeError(
            Exception(
              'Cannot connect to EcoCycle AI Server (Port 8001). Please make sure Uvicorn is running.',
            ),
          );
        }
      }).toJS;

      xhr.addEventListener('loadend', onLoadEndFn);
      xhr.addEventListener('error', onErrorFn);
      xhr.send(formData);
    } catch (e) {
      if (!completer.isCompleted) {
        completer.completeError(e);
      }
    }
    return completer.future;
  }

  Future<(int, String)> _uploadMultipartIo(
    Uint8List bytes,
    String fileName,
    String mimeType,
  ) async {
    final boundary =
        '----EcoCycleBoundary${DateTime.now().millisecondsSinceEpoch}';
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(_kAiPredictUrl));
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );

      final headerPart = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$fileName"\r\n'
        'Content-Type: $mimeType\r\n\r\n',
      );
      final footerPart = utf8.encode('\r\n--$boundary--\r\n');

      request.add(headerPart);
      request.add(bytes);
      request.add(footerPart);

      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (response.statusCode, body);
    } on SocketException {
      throw Exception(
        'Cannot connect to EcoCycle AI Server (Port 8001). Please make sure Uvicorn is running.',
      );
    } finally {
      client.close();
    }
  }

  Future<ScanItemMap> _classifySingleImageWithAI(XFile imageFile) async {
    final bytes = await imageFile.readAsBytes();
    final mimeType = _resolveMimeType(imageFile);
    final fileName = _resolveSafeFileName(imageFile, mimeType);

    final (statusCode, responseBody) = kIsWeb
        ? await _uploadMultipartWeb(bytes, fileName, mimeType)
        : await _uploadMultipartIo(bytes, fileName, mimeType);

    if (statusCode == 0) {
      throw Exception(
        'Cannot connect to EcoCycle AI Server (Port 8001). Make sure Uvicorn & CORS are enabled.',
      );
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(responseBody);
    } catch (_) {
      decoded = null;
    }

    if (statusCode < 200 || statusCode >= 300) {
      final detail = decoded is Map ? decoded['detail']?.toString() : null;
      throw Exception(detail ?? 'AI Server error ($statusCode)');
    }

    if (decoded is! Map<String, dynamic>) {
      throw Exception('Invalid JSON response from AI server.');
    }

    final matched = _mapApiPredictionToClass(decoded);
    if (matched == null) {
      throw Exception(
        'Detected "${decoded['predicted_class']}" — only Plastic, Metal/Cans, Cardboard, and Paper are accepted for pickup.',
      );
    }

    final rawConf = (decoded['confidence'] as num?)?.toDouble() ?? 0.95;
    final confPercent = rawConf <= 1.0
        ? (rawConf * 100).round()
        : rawConf.round();

    return {...matched, 'confidence': confPercent};
  }

  Future<void> _handleStartScan() async {
    if (_imageFiles.isEmpty || _isScanning) return;

    setState(() {
      _isScanning = true;
      _detectedItems = [];
      _errorMsg = null;
    });

    try {
      final Map<String, ScanItemMap> grouped = {};
      final List<ScanItemMap> newHistoryEntries = [];
      final timeFormatted = TimeOfDay.now().format(context);

      for (final file in _imageFiles) {
        final res = await _classifySingleImageWithAI(file);
        final id = res['pickupId'].toString();
        final conf = res['confidence'] as int;

        if (grouped.containsKey(id)) {
          final existing = grouped[id]!;
          existing['quantity'] = (existing['quantity'] as int) + 1;
          final prevConf = existing['confidenceNum'] as int;
          existing['confidenceNum'] = max(prevConf, conf);
        } else {
          grouped[id] = {...res, 'quantity': 1, 'confidenceNum': conf};
        }

        newHistoryEntries.add({
          'id': DateTime.now().microsecondsSinceEpoch,
          'type': res['type'],
          'category': res['category'],
          'confidence': '$conf%',
          'pointsPerUnit': res['pointsPerUnit'],
          'time': timeFormatted,
        });
      }

      if (!mounted) return;
      setState(() {
        _detectedItems = grouped.values.toList();
        _scanHistory = [
          ...newHistoryEntries.reversed,
          ..._scanHistory,
        ].take(5).toList();
      });
    } catch (e) {
      if (!mounted) return;
      final cleanMsg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _errorMsg = cleanMsg.isNotEmpty
            ? cleanMsg
            : 'Failed to analyze images. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  void _handleReset() {
    setState(() {
      _imageFiles.clear();
      _detectedItems = [];
      _isScanning = false;
      _errorMsg = null;
    });
  }

  void _updateDetectedQty(int index, int delta) {
    setState(() {
      final current = _detectedItems[index]['quantity'] as int;
      final next = current + delta;
      if (next >= 1) {
        _detectedItems[index]['quantity'] = next;
      }
    });
  }

  void _removeDetectedItem(int index) {
    setState(() {
      _detectedItems.removeAt(index);
    });
  }

  double get _totalEstimatedPoints {
    double sum = 0;
    for (final item in _detectedItems) {
      final perUnit = (item['pointsPerUnit'] as num).toDouble();
      final qty = item['quantity'] as int;
      sum += perUnit * qty;
    }
    return (sum * 100).round() / 100;
  }

  double get _totalEstimatedEgp {
    double sum = 0;
    for (final item in _detectedItems) {
      final price = (item['unitPriceEgp'] as num).toDouble();
      final qty = item['quantity'] as int;
      sum += price * qty;
    }
    return double.parse(sum.toStringAsFixed(3));
  }

  String _formatNum(num value) {
    final d = value.toDouble();
    if (d == d.roundToDouble()) return d.toInt().toString();
    return d.toString();
  }

  void _handlePickupRequest() {
    if (_detectedItems.isEmpty) {
      widget.onNavigateToPickup?.call();
      return;
    }

    final Map<String, int> itemsMap = {};
    final List<String> summaryParts = [];

    for (final item in _detectedItems) {
      final id = item['pickupId'].toString();
      final qty = item['quantity'] as int;
      final label = item['category'].toString();
      itemsMap[id] = (itemsMap[id] ?? 0) + qty;
      summaryParts.add('${qty}x $label');
    }

    final first = _detectedItems.first;
    final scannedItemPayload = <String, dynamic>{
      'id': first['pickupId'],
      'label': summaryParts.join(', '),
      'quantity': first['quantity'],
      'items': itemsMap,
      'estimatedPoints': _totalEstimatedPoints,
    };

    if (widget.onSchedulePickupWithItem != null) {
      widget.onSchedulePickupWithItem!(scannedItemPayload);
    } else if (widget.onNavigateToPickup != null) {
      widget.onNavigateToPickup!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final double screenWidth = MediaQuery.of(context).size.width;
    final bool isWide = screenWidth >= 820;
    final bool isSmallScreen = screenWidth < 360;
    final String err = _errorMsg ?? '';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
            onUserDataChanged: widget.onUserDataChanged,
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isSmallScreen ? 12 : 20,
                      vertical: 18,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        RichText(
                          textAlign: TextAlign.center,
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: isSmallScreen ? 20 : 25,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textDark,
                            ),
                            children: const [
                              TextSpan(
                                text: 'AI ',
                                style: TextStyle(color: Color(0xFF006847)),
                              ),
                              TextSpan(text: 'WASTE SCANNER'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Upload one or multiple photos of your recyclable items. Our AI classifies each material and calculates your EcoPoints (10 Pts = 1 EGP).',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textMuted,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (err.isNotEmpty) _buildErrorAlert(err),
                        if (isWide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: _buildUploadCard(isSmallScreen)),
                              const SizedBox(width: 18),
                              Expanded(child: _buildResultsCard(isSmallScreen)),
                            ],
                          )
                        else ...[
                          _buildUploadCard(isSmallScreen),
                          const SizedBox(height: 16),
                          _buildResultsCard(isSmallScreen),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorAlert(String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFE4E6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECDD3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFE11D48), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFFE11D48),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18, color: Color(0xFFE11D48)),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => setState(() => _errorMsg = null),
          ),
        ],
      ),
    );
  }

  Widget _buildUploadCard(bool isSmallScreen) {
    return Container(
      padding: EdgeInsets.all(isSmallScreen ? 14 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_imageFiles.isEmpty) ...[
            InkWell(
              onTap: _pickMultipleFromGallery,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 230,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF006847).withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: const BoxDecoration(
                        color: AppColors.badgeGreen,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.collections_rounded,
                        color: Color(0xFF006847),
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Upload Item Photos',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Select one or multiple images from your device',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Text(
                        'Multi-image PNG, JPG, WEBP supported',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickFromCamera,
              icon: const Icon(Icons.camera_alt_rounded, size: 18),
              label: const Text(
                'Open Device Camera',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF006847),
                side: const BorderSide(color: Color(0xFF006847)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ] else ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Selected Photos (${_imageFiles.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: AppColors.textDark,
                  ),
                ),
                if (!_isScanning)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton.icon(
                        onPressed: _pickMultipleFromGallery,
                        icon: const Icon(Icons.add_photo_alternate, size: 17),
                        label: const Text(
                          'Add More',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF006847),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Capture another photo',
                        onPressed: _pickFromCamera,
                        icon: const Icon(
                          Icons.camera_alt_outlined,
                          size: 19,
                          color: Color(0xFF006847),
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Stack(
                children: [
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _imageFiles.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: _imageFiles.length == 1 ? 1 : 2,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: _imageFiles.length == 1 ? 1.45 : 1.15,
                    ),
                    itemBuilder: (context, idx) {
                      final file = _imageFiles[idx];
                      return Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: kIsWeb
                                    ? Image.network(
                                        file.path,
                                        fit: BoxFit.contain,
                                      )
                                    : Image.file(
                                        File(file.path),
                                        fit: BoxFit.contain,
                                      ),
                              ),
                              if (!_isScanning)
                                Positioned(
                                  top: 6,
                                  right: 6,
                                  child: InkWell(
                                    onTap: () => _removeImageAt(idx),
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: const BoxDecoration(
                                        color: Colors.black54,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.close,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              Positioned(
                                bottom: 6,
                                left: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '#${idx + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  if (_isScanning)
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          color: Colors.black54,
                          child: Stack(
                            children: [
                              AnimatedBuilder(
                                animation: _scanLineController,
                                builder: (context, child) {
                                  return Positioned(
                                    top: 12 + (_scanLineController.value * 160),
                                    left: 12,
                                    right: 12,
                                    child: Container(
                                      height: 3,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF22C55E),
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFF22C55E)
                                                .withValues(alpha: 0.8),
                                            blurRadius: 10,
                                            spreadRadius: 2,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(
                                      color: Colors.white,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'AI Analyzing ${_imageFiles.length} Photo(s)...',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_detectedItems.isEmpty && !_isScanning) ...[
              ElevatedButton.icon(
                onPressed: _handleStartScan,
                icon: const Icon(Icons.memory_rounded, size: 18),
                label: Text(
                  _imageFiles.length > 1
                      ? 'CLASSIFY ALL (${_imageFiles.length} PHOTOS)'
                      : 'CLASSIFY WITH AI',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF006847),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton(
              onPressed: _isScanning ? null : _handleReset,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textDark,
                side: const BorderSide(color: AppColors.border),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Clear All Photos',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResultsCard(bool isSmallScreen) {
    return Container(
      padding: EdgeInsets.all(isSmallScreen ? 14 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Classification Results',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 14),
          if (_imageFiles.isEmpty && _detectedItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 12),
              child: Column(
                children: [
                  Icon(
                    Icons.qr_code_scanner_rounded,
                    size: 46,
                    color: const Color(0xFF006847).withValues(alpha: 0.45),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Upload or capture one or more photos to identify material types and calculate earned EcoPoints.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          if (_isScanning)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Column(
                children: [
                  CircularProgressIndicator(color: Color(0xFF006847)),
                  SizedBox(height: 14),
                  Text(
                    'Running computer vision model & calculating rewards...',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          if (_detectedItems.isNotEmpty && !_isScanning) ...[
            ...List.generate(_detectedItems.length, (idx) {
              final item = _detectedItems[idx];
              final qty = item['quantity'] as int;
              final ptsPerUnit = item['pointsPerUnit'] as num;
              final priceEgp = item['unitPriceEgp'] as num;

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.badgeGreen,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            item['category'].toString(),
                            style: const TextStyle(
                              color: Color(0xFF006847),
                              fontWeight: FontWeight.w800,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Confidence: ${item['confidenceNum']}%',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const Spacer(),
                        if (_detectedItems.length > 1)
                          InkWell(
                            onTap: () => _removeDetectedItem(idx),
                            child: const Icon(
                              Icons.delete_outline,
                              size: 18,
                              color: Color(0xFFE11D48),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item['type'].toString(),
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Rate: ${_formatNum(ptsPerUnit)} Pts (${_formatNum(priceEgp)} EGP) / ${item['unitLabel']}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _qtyButton(
                              icon: Icons.remove,
                              onTap: () => _updateDetectedQty(idx, -1),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                              ),
                              child: Text(
                                '$qty',
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            _qtyButton(
                              icon: Icons.add,
                              isPrimary: true,
                              onTap: () => _updateDetectedQty(idx, 1),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: Color(0xFF006847),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item['tip'].toString(),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textMuted,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.badgeGreen,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF006847).withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.card_giftcard_rounded,
                      color: Color(0xFF006847),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Total Estimated Reward (10 Pts = 1 EGP)',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '+${_formatNum(_totalEstimatedPoints)} EcoPoints (${_formatNum(_totalEstimatedEgp)} EGP)',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF006847),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: _handlePickupRequest,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF006847),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                _detectedItems.length > 1
                    ? 'SCHEDULE PICKUP WITH ALL (${_detectedItems.length} TYPES)'
                    : 'SCHEDULE PICKUP WITH THIS ITEM',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
          if (_scanHistory.isNotEmpty && !_isScanning) ...[
            const SizedBox(height: 18),
            const Divider(),
            const SizedBox(height: 8),
            const Text(
              'Recent Session Scans',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 8),
            ..._scanHistory.map(
              (item) => Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${item['type']} (${item['confidence']})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark,
                        ),
                      ),
                    ),
                    Text(
                      '+${_formatNum(item['pointsPerUnit'] as num)} Pts/unit • ${item['time']}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _qtyButton({
    required IconData icon,
    required VoidCallback onTap,
    bool isPrimary = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: isPrimary ? const Color(0xFF006847) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isPrimary ? const Color(0xFF006847) : AppColors.border,
          ),
        ),
        child: Icon(
          icon,
          size: 16,
          color: isPrimary ? Colors.white : AppColors.textDark,
        ),
      ),
    );
  }
}
