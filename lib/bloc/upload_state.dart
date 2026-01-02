import 'package:equatable/equatable.dart';

class UploadState extends Equatable {
  final bool isUploading;
  final bool isSuccess;
  final String? errorMessage;
  final Map<String, dynamic>? responseData;
  final bool showRetryDialog;
  final String? pendingZipPath;
  final String? pendingProjectName;

  const UploadState({
    this.isUploading = false,
    this.isSuccess = false,
    this.errorMessage,
    this.responseData,
    this.showRetryDialog = false,
    this.pendingZipPath,
    this.pendingProjectName,
  });

  UploadState copyWith({
    bool? isUploading,
    bool? isSuccess,
    String? errorMessage,
    Map<String, dynamic>? responseData,
    bool? showRetryDialog,
    String? pendingZipPath,
    String? pendingProjectName,
    bool clearErrorMessage = false,
    bool clearResponseData = false,
    bool clearPendingData = false,
  }) {
    return UploadState(
      isUploading: isUploading ?? this.isUploading,
      isSuccess: isSuccess ?? this.isSuccess,
      errorMessage: clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      responseData: clearResponseData ? null : (responseData ?? this.responseData),
      showRetryDialog: showRetryDialog ?? this.showRetryDialog,
      pendingZipPath: clearPendingData ? null : (pendingZipPath ?? this.pendingZipPath),
      pendingProjectName: clearPendingData ? null : (pendingProjectName ?? this.pendingProjectName),
    );
  }

  @override
  List<Object?> get props => [
        isUploading,
        isSuccess,
        errorMessage,
        responseData,
        showRetryDialog,
        pendingZipPath,
        pendingProjectName,
      ];
}

