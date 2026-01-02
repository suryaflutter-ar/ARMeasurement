import 'package:equatable/equatable.dart';

abstract class UploadEvent extends Equatable {
  const UploadEvent();

  @override
  List<Object?> get props => [];
}

class UploadRoomPlan extends UploadEvent {
  final String zipPath;
  final String projectName;

  const UploadRoomPlan({
    required this.zipPath,
    required this.projectName,
  });

  @override
  List<Object> get props => [zipPath, projectName];
}

class RetryUpload extends UploadEvent {}

class CancelUpload extends UploadEvent {}

class ResetUploadState extends UploadEvent {}

