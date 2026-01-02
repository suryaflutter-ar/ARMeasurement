import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'upload_event.dart';
import 'upload_state.dart';

class UploadBloc extends Bloc<UploadEvent, UploadState> {
  static const String _baseUrl =
      'https://5olwwwcks8.execute-api.us-east-1.amazonaws.com/dev';
  static const String _apiKey = 'ntpnOdu7aD77e2VYRXTLe6orcf557LrK9ymz53Zp';

  UploadBloc() : super(const UploadState()) {
    on<UploadRoomPlan>(_onUploadRoomPlan);
    on<RetryUpload>(_onRetryUpload);
    on<CancelUpload>(_onCancelUpload);
    on<ResetUploadState>(_onResetUploadState);
  }

  Future<void> _onUploadRoomPlan(
    UploadRoomPlan event,
    Emitter<UploadState> emit,
  ) async {
    emit(state.copyWith(
      isUploading: true,
      isSuccess: false,
      errorMessage: null,
      showRetryDialog: false,
      pendingZipPath: event.zipPath,
      pendingProjectName: event.projectName,
      clearErrorMessage: true,
    ));

    await _performUpload(event.zipPath, event.projectName, emit);
  }

  Future<void> _onRetryUpload(
    RetryUpload event,
    Emitter<UploadState> emit,
  ) async {
    final zipPath = state.pendingZipPath;
    final projectName = state.pendingProjectName;

    if (zipPath == null || projectName == null) {
      _showErrorToast('Cannot retry: missing upload data');
      emit(state.copyWith(
        isUploading: false,
        showRetryDialog: false,
        clearPendingData: true,
      ));
      return;
    }

    emit(state.copyWith(
      isUploading: true,
      isSuccess: false,
      errorMessage: null,
      showRetryDialog: false,
      clearErrorMessage: true,
    ));

    await _performUpload(zipPath, projectName, emit);
  }

  void _onCancelUpload(CancelUpload event, Emitter<UploadState> emit) {
    print('SURYA ❌ Upload cancelled by user');
    emit(const UploadState());
  }

  Future<void> _performUpload(
    String zipPath,
    String projectName,
    Emitter<UploadState> emit,
  ) async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(minutes: 5),
      receiveTimeout: const Duration(minutes: 5),
      sendTimeout: const Duration(minutes: 5),
    ));

    try {
      // Validate file exists
      final zipFile = File(zipPath);
      if (!await zipFile.exists()) {
        _showErrorToast('ZIP file does not exist');
        emit(state.copyWith(
          isUploading: false,
          isSuccess: false,
          errorMessage: 'ZIP file does not exist',
          showRetryDialog: true,
        ));
        return;
      }

      final zipFileName = zipPath.split('/').last;
      final fileSize = await zipFile.length();
      print('SURYA 📤 File: $zipFileName ($fileSize bytes)');

      // ========== STEP 1: Get Pre-signed URL ==========
      print('SURYA 📤 ========== STEP 1: GET PRE-SIGNED URL ==========');
      print('SURYA 📤 URL: $_baseUrl/get_upload_url');

      final presignedResponse = await dio.post(
        '$_baseUrl/get_upload_url',
        data: {
          'filename': zipFileName,
          'projectName': projectName,
        },
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'X-Api-Key': _apiKey,
          },
        ),
      );

      print('SURYA 📥 Presigned Response: ${presignedResponse.data}');

      final presignedData = _parseResponse(presignedResponse.data);

      // Data is inside 'data' object
      final dataObj = presignedData['data'] as Map<String, dynamic>?;

      final uploadUrl = dataObj?['uploadUrl']?.toString();
      final uploadId = dataObj?['uploadId']?.toString();
      final fields = dataObj?['fields'] as Map<String, dynamic>?;

      if (uploadUrl == null || uploadId == null || fields == null) {
        final errorMessage = presignedData['message']?.toString() ?? 'Invalid response from server';
        print('SURYA ❌ $errorMessage');
        _showErrorToast(errorMessage);
        emit(state.copyWith(
          isUploading: false,
          isSuccess: false,
          errorMessage: errorMessage,
          showRetryDialog: true,
        ));
        return;
      }

      print('SURYA ✅ Got pre-signed URL');
      print('SURYA 📤 Upload URL: $uploadUrl');
      print('SURYA 📤 Upload ID: $uploadId');

      // ========== STEP 2: Upload to S3 ==========
      print('SURYA 📤 ========== STEP 2: UPLOAD TO S3 ==========');
      print('SURYA 📤 URL: $uploadUrl');

      // Build form data with fields in exact order (file must be last)
      final formData = FormData();

      // Add all fields from presigned response in order
      final fieldOrder = [
        'Content-Type',
        'key',
        'x-amz-algorithm',
        'x-amz-credential',
        'x-amz-date',
        'x-amz-security-token',
        'policy',
        'x-amz-signature',
      ];

      for (final fieldName in fieldOrder) {
        final value = fields[fieldName]?.toString();
        if (value != null) {
          formData.fields.add(MapEntry(fieldName, value));
          print('SURYA 📤 Field: $fieldName = ${value.length > 50 ? '${value.substring(0, 50)}...' : value}');
        }
      }

      // Add file last (IMPORTANT!)
      formData.files.add(MapEntry(
        'file',
        await MultipartFile.fromFile(zipPath, filename: zipFileName),
      ));
      print('SURYA 📤 File added: $zipFileName');

      print('SURYA 📤 Uploading to S3...');

      final s3Response = await dio.post(
        uploadUrl,
        data: formData,
        options: Options(
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      print('SURYA 📥 S3 Status: ${s3Response.statusCode}');

      // 204 No Content = Success
      if (s3Response.statusCode != 204 && s3Response.statusCode != 200) {
        final errorMessage = 'Failed to upload file to storage';
        print('SURYA ❌ $errorMessage (Status: ${s3Response.statusCode})');
        _showErrorToast(errorMessage);
        emit(state.copyWith(
          isUploading: false,
          isSuccess: false,
          errorMessage: errorMessage,
          showRetryDialog: true,
        ));
        return;
      }

      print('SURYA ✅ File uploaded to S3 successfully');

      // ========== STEP 3: Poll for Status ==========
      print('SURYA 📤 ========== STEP 3: POLL FOR STATUS ==========');
      print('SURYA 📤 URL: $_baseUrl/upload_status/$uploadId');

      const maxAttempts = 60; // Max 2 minutes (60 * 2 seconds)
      var attempts = 0;
      var isCompleted = false;
      Map<String, dynamic>? finalData;

      while (!isCompleted && attempts < maxAttempts) {
        attempts++;
        print('SURYA 📤 Polling attempt $attempts...');

        await Future.delayed(const Duration(seconds: 2));

        try {
          final statusResponse = await dio.get(
            '$_baseUrl/upload_status/$uploadId',
            options: Options(
              headers: {'X-Api-Key': _apiKey},
            ),
          );

          print('SURYA 📥 Status Response: ${statusResponse.data}');

          final statusData = _parseResponse(statusResponse.data);
          final data = statusData['data'] as Map<String, dynamic>?;
          final uploadStatus = data?['uploadStatus']?.toString();

          print('SURYA 📥 Upload Status: $uploadStatus');

          if (uploadStatus == 'completed') {
            isCompleted = true;
            finalData = statusData;
            print('SURYA ✅ Processing completed!');
          } else if (uploadStatus == 'failed' || uploadStatus == 'error') {
            final errorMessage = statusData['message']?.toString() ?? 'Processing failed';
            print('SURYA ❌ $errorMessage');
            _showErrorToast(errorMessage);
            emit(state.copyWith(
              isUploading: false,
              isSuccess: false,
              errorMessage: errorMessage,
              showRetryDialog: true,
            ));
            return;
          }
          // Continue polling for 'processing', 'pending', etc.
        } catch (e) {
          print('SURYA ⚠️ Polling error: $e');
          // Continue polling on error
        }
      }

      if (!isCompleted) {
        const errorMessage = 'Processing timed out. Please try again.';
        print('SURYA ❌ $errorMessage');
        _showErrorToast(errorMessage);
        emit(state.copyWith(
          isUploading: false,
          isSuccess: false,
          errorMessage: errorMessage,
          showRetryDialog: true,
        ));
        return;
      }

      // Success!
      final message = finalData?['message']?.toString() ?? 'Upload successful';
      print('SURYA ✅ $message');
      _showSuccessToast(message);

      emit(state.copyWith(
        isUploading: false,
        isSuccess: true,
        responseData: finalData,
        showRetryDialog: false,
        clearPendingData: true,
      ));

    } on DioException catch (e) {
      final errorMessage = _extractErrorMessage(e);
      print('SURYA ❌ DioException: $errorMessage');
      print('SURYA ❌ Status: ${e.response?.statusCode}');
      print('SURYA ❌ Response: ${e.response?.data}');

      _showErrorToast(errorMessage);
      emit(state.copyWith(
        isUploading: false,
        isSuccess: false,
        errorMessage: errorMessage,
        showRetryDialog: true,
      ));
    } catch (e) {
      print('SURYA ❌ Exception: $e');
      final errorMessage = 'Upload failed: ${e.toString()}';
      _showErrorToast(errorMessage);
      emit(state.copyWith(
        isUploading: false,
        isSuccess: false,
        errorMessage: errorMessage,
        showRetryDialog: true,
      ));
    }
  }

  Map<String, dynamic> _parseResponse(dynamic data) {
    if (data is Map<String, dynamic>) {
      return data;
    } else if (data is String) {
      try {
        return json.decode(data) as Map<String, dynamic>;
      } catch (_) {
        return {'status': false, 'message': data};
      }
    }
    return {'status': false, 'message': 'Invalid response'};
  }

  String _extractErrorMessage(DioException e) {
    if (e.response?.data != null) {
      final data = e.response!.data;
      if (data is Map) {
        return data['message']?.toString() ?? 'Server error: ${e.response?.statusCode}';
      } else if (data is String) {
        try {
          final jsonData = json.decode(data) as Map<String, dynamic>;
          return jsonData['message']?.toString() ?? 'Server error: ${e.response?.statusCode}';
        } catch (_) {
          return 'Server error: ${e.response?.statusCode}';
        }
      }
    }

    if (e.type == DioExceptionType.connectionTimeout) {
      return 'Connection timeout. Please try again.';
    } else if (e.type == DioExceptionType.receiveTimeout) {
      return 'Server took too long to respond. Please try again.';
    } else if (e.type == DioExceptionType.sendTimeout) {
      return 'Upload timeout. Please check your connection.';
    }

    return 'Unable to connect to server. Please check your internet connection.';
  }

  void _showErrorToast(String message) {
    Fluttertoast.showToast(
      msg: message,
      toastLength: Toast.LENGTH_LONG,
      gravity: ToastGravity.BOTTOM,
      backgroundColor: Colors.red,
      textColor: Colors.white,
      fontSize: 16.0,
    );
  }

  void _showSuccessToast(String message) {
    Fluttertoast.showToast(
      msg: message,
      toastLength: Toast.LENGTH_SHORT,
      gravity: ToastGravity.BOTTOM,
      backgroundColor: Colors.green,
      textColor: Colors.white,
      fontSize: 16.0,
    );
  }

  void _onResetUploadState(ResetUploadState event, Emitter<UploadState> emit) {
    emit(const UploadState());
  }
}
