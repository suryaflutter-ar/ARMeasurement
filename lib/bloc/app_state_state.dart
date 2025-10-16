import 'package:equatable/equatable.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';
import 'app_state_event.dart';

class AppState extends Equatable {
  final DeviceCapabilities? deviceCapabilities;
  final bool isLoadingCapabilities;
  final String? capabilitiesError;
  final MeasurementMode? measurementMode;
  final FloorPlan? currentFloorPlan;
  final bool isLoading;
  final String? errorMessage;
  final AppScreen currentScreen;
  final String? processingStatus;

  const AppState({
    this.deviceCapabilities,
    this.isLoadingCapabilities = false,
    this.capabilitiesError,
    this.measurementMode,
    this.currentFloorPlan,
    this.isLoading = false,
    this.errorMessage,
    this.currentScreen = AppScreen.splash,
    this.processingStatus,
  });

  AppState copyWith({
    DeviceCapabilities? deviceCapabilities,
    bool? isLoadingCapabilities,
    String? capabilitiesError,
    MeasurementMode? measurementMode,
    FloorPlan? currentFloorPlan,
    bool? isLoading,
    String? errorMessage,
    AppScreen? currentScreen,
    String? processingStatus,
    bool clearCapabilitiesError = false,
    bool clearErrorMessage = false,
    bool clearMeasurementMode = false,
    bool clearCurrentFloorPlan = false,
    bool clearProcessingStatus = false,
  }) {
    return AppState(
      deviceCapabilities: deviceCapabilities ?? this.deviceCapabilities,
      isLoadingCapabilities: isLoadingCapabilities ?? this.isLoadingCapabilities,
      capabilitiesError: clearCapabilitiesError ? null : (capabilitiesError ?? this.capabilitiesError),
      measurementMode: clearMeasurementMode ? null : (measurementMode ?? this.measurementMode),
      currentFloorPlan: clearCurrentFloorPlan ? null : (currentFloorPlan ?? this.currentFloorPlan),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      currentScreen: currentScreen ?? this.currentScreen,
      processingStatus: clearProcessingStatus ? null : (processingStatus ?? this.processingStatus),
    );
  }

  // Computed properties
  bool get hasFloorPlan => currentFloorPlan != null;
  
  bool get canUseAR => deviceCapabilities?.supportsBasicAR ?? false;
  
  bool get canUseLiDAR => deviceCapabilities?.hasLiDAR ?? false;

  MeasurementMode get recommendedMode => deviceCapabilities?.recommendedMode ?? MeasurementMode.photoProcessing;

  @override
  List<Object?> get props => [
    deviceCapabilities,
    isLoadingCapabilities,
    capabilitiesError,
    measurementMode,
    currentFloorPlan,
    isLoading,
    errorMessage,
    currentScreen,
    processingStatus,
  ];
}
