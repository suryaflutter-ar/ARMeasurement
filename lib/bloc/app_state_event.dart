import 'package:equatable/equatable.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';

abstract class AppStateEvent extends Equatable {
  const AppStateEvent();

  @override
  List<Object?> get props => [];
}

// Device capabilities events
class LoadDeviceCapabilities extends AppStateEvent {}

class DeviceCapabilitiesLoaded extends AppStateEvent {
  final DeviceCapabilities capabilities;

  const DeviceCapabilitiesLoaded(this.capabilities);

  @override
  List<Object> get props => [capabilities];
}

class DeviceCapabilitiesError extends AppStateEvent {
  final String error;

  const DeviceCapabilitiesError(this.error);

  @override
  List<Object> get props => [error];
}

// Measurement mode events
class SetMeasurementMode extends AppStateEvent {
  final MeasurementMode? mode;

  const SetMeasurementMode(this.mode);

  @override
  List<Object?> get props => [mode];
}

// Floor plan events
class SetCurrentFloorPlan extends AppStateEvent {
  final FloorPlan? floorPlan;

  const SetCurrentFloorPlan(this.floorPlan);

  @override
  List<Object?> get props => [floorPlan];
}

// Loading state events
class SetLoadingState extends AppStateEvent {
  final bool isLoading;

  const SetLoadingState(this.isLoading);

  @override
  List<Object> get props => [isLoading];
}

// Error message events
class SetErrorMessage extends AppStateEvent {
  final String? errorMessage;

  const SetErrorMessage(this.errorMessage);

  @override
  List<Object?> get props => [errorMessage];
}

// Current screen events
class SetCurrentScreen extends AppStateEvent {
  final AppScreen screen;

  const SetCurrentScreen(this.screen);

  @override
  List<Object> get props => [screen];
}

// Processing status events
class SetProcessingStatus extends AppStateEvent {
  final String? status;

  const SetProcessingStatus(this.status);

  @override
  List<Object?> get props => [status];
}

// App screen enum
enum AppScreen {
  splash,
  home,
  arMeasurement,
  photoCapture,
  floorPlanView,
  settings,
}
