import 'dart:io';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as path;
import '../models/floor_plan.dart';

class ApiService {
  late final Dio _dio;
  static const String _baseUrl = 'http://your-python-server.com/api'; // Replace with your server URL
  static const Duration _timeout = Duration(seconds: 30);

  ApiService({String? baseUrl}) {
    _dio = Dio(BaseOptions(
      baseUrl: baseUrl ?? _baseUrl,
      connectTimeout: _timeout,
      receiveTimeout: _timeout,
      sendTimeout: _timeout,
      headers: {
        'Content-Type': 'application/json',
      },
    ));

    _dio.interceptors.add(LogInterceptor(
      requestBody: true,
      responseBody: true,
      logPrint: (obj) => print(obj),
    ));
  }

  Future<ProcessingResult> processPhotosForFloorPlan({
    required List<String> photoPaths,
    required String sessionId,
    Map<String, dynamic>? metadata,
  }) async {
    final stopwatch = Stopwatch()..start();

    try {
      // Prepare form data
      final formData = FormData();
      
      // Add photos
      for (int i = 0; i < photoPaths.length; i++) {
        final file = File(photoPaths[i]);
        final fileName = path.basename(file.path);
        formData.files.add(MapEntry(
          'photos',
          await MultipartFile.fromFile(file.path, filename: fileName),
        ));
      }

      // Add metadata
      formData.fields.addAll([
        MapEntry('session_id', sessionId),
        MapEntry('photo_count', photoPaths.length.toString()),
        if (metadata != null) MapEntry('metadata', jsonEncode(metadata)),
      ]);

      // Send request
      final response = await _dio.post(
        '/process-photos',
        data: formData,
        options: Options(
          headers: {
            'Content-Type': 'multipart/form-data',
          },
        ),
      );

      stopwatch.stop();

      if (response.statusCode == 200) {
        final data = response.data;
        
        if (data['success'] == true && data['floor_plan'] != null) {
          final floorPlan = FloorPlan.fromJson(data['floor_plan']);
          return ProcessingResult(
            success: true,
            floorPlan: floorPlan,
            processingTime: stopwatch.elapsedMilliseconds / 1000.0,
            debugInfo: data['debug_info'],
          );
        } else {
          return ProcessingResult(
            success: false,
            error: data['error'] ?? 'Unknown processing error',
            processingTime: stopwatch.elapsedMilliseconds / 1000.0,
          );
        }
      } else {
        return ProcessingResult(
          success: false,
          error: 'Server error: ${response.statusCode}',
          processingTime: stopwatch.elapsedMilliseconds / 1000.0,
        );
      }
    } on DioException catch (e) {
      stopwatch.stop();
      return ProcessingResult(
        success: false,
        error: _handleDioError(e),
        processingTime: stopwatch.elapsedMilliseconds / 1000.0,
      );
    } catch (e) {
      stopwatch.stop();
      return ProcessingResult(
        success: false,
        error: 'Unexpected error: $e',
        processingTime: stopwatch.elapsedMilliseconds / 1000.0,
      );
    }
  }

  Future<Map<String, dynamic>> getProcessingStatus(String sessionId) async {
    try {
      final response = await _dio.get('/status/$sessionId');
      return response.data;
    } on DioException catch (e) {
      throw Exception(_handleDioError(e));
    }
  }

  Future<List<String>> getSupportedFormats() async {
    try {
      final response = await _dio.get('/supported-formats');
      return List<String>.from(response.data['formats']);
    } on DioException catch (e) {
      throw Exception(_handleDioError(e));
    }
  }

  Future<Map<String, dynamic>> getServerInfo() async {
    try {
      final response = await _dio.get('/info');
      return response.data;
    } on DioException catch (e) {
      throw Exception(_handleDioError(e));
    }
  }

  Future<bool> testConnection() async {
    try {
      final response = await _dio.get('/health');
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  Future<ProcessingResult> processPhotosBatch({
    required List<String> photoPaths,
    required String sessionId,
    int batchSize = 5,
    Map<String, dynamic>? metadata,
  }) async {
    final stopwatch = Stopwatch()..start();

    try {
      final batches = <List<String>>[];
      for (int i = 0; i < photoPaths.length; i += batchSize) {
        final end = (i + batchSize < photoPaths.length) ? i + batchSize : photoPaths.length;
        batches.add(photoPaths.sublist(i, end));
      }

      final List<ProcessingResult> batchResults = [];
      
      for (int i = 0; i < batches.length; i++) {
        final batchResult = await processPhotosForFloorPlan(
          photoPaths: batches[i],
          sessionId: '${sessionId}_batch_$i',
          metadata: {
            ...?metadata,
            'batch_index': i,
            'total_batches': batches.length,
          },
        );
        batchResults.add(batchResult);
      }

      // Merge results
      final mergedResult = await _mergeProcessingResults(batchResults, sessionId);
      stopwatch.stop();
      
      return mergedResult.copyWith(
        processingTime: stopwatch.elapsedMilliseconds / 1000.0,
      );
    } catch (e) {
      stopwatch.stop();
      return ProcessingResult(
        success: false,
        error: 'Batch processing error: $e',
        processingTime: stopwatch.elapsedMilliseconds / 1000.0,
      );
    }
  }

  Future<ProcessingResult> _mergeProcessingResults(
    List<ProcessingResult> results,
    String sessionId,
  ) async {
    try {
      final response = await _dio.post('/merge-results', data: {
        'session_id': sessionId,
        'results': results.map((r) => r.toJson()).toList(),
      });

      if (response.statusCode == 200 && response.data['success'] == true) {
        return ProcessingResult.fromJson(response.data);
      } else {
        return ProcessingResult(
          success: false,
          error: response.data['error'] ?? 'Failed to merge results',
          processingTime: 0.0,
        );
      }
    } on DioException catch (e) {
      return ProcessingResult(
        success: false,
        error: _handleDioError(e),
        processingTime: 0.0,
      );
    }
  }

  String _handleDioError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        return 'Connection timeout - please check your internet connection';
      case DioExceptionType.sendTimeout:
        return 'Send timeout - the request took too long to send';
      case DioExceptionType.receiveTimeout:
        return 'Receive timeout - the server took too long to respond';
      case DioExceptionType.badResponse:
        final statusCode = e.response?.statusCode;
        final message = e.response?.data?['error'] ?? 'Unknown server error';
        return 'Server error ($statusCode): $message';
      case DioExceptionType.cancel:
        return 'Request was cancelled';
      case DioExceptionType.connectionError:
        return 'Connection error - please check your internet connection';
      default:
        return 'Network error: ${e.message}';
    }
  }

  void updateBaseUrl(String newBaseUrl) {
    _dio.options.baseUrl = newBaseUrl;
  }

  void setAuthToken(String token) {
    _dio.options.headers['Authorization'] = 'Bearer $token';
  }

  void removeAuthToken() {
    _dio.options.headers.remove('Authorization');
  }
}

extension ProcessingResultExtension on ProcessingResult {
  ProcessingResult copyWith({
    bool? success,
    String? error,
    FloorPlan? floorPlan,
    double? processingTime,
    Map<String, dynamic>? debugInfo,
  }) {
    return ProcessingResult(
      success: success ?? this.success,
      error: error ?? this.error,
      floorPlan: floorPlan ?? this.floorPlan,
      processingTime: processingTime ?? this.processingTime,
      debugInfo: debugInfo ?? this.debugInfo,
    );
  }
}
