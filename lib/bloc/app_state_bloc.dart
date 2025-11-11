import 'package:flutter_bloc/flutter_bloc.dart';
import '../services/device_detection_service.dart';
import '../models/device_capabilities.dart';
import 'app_state_event.dart';
import 'app_state_state.dart';

class AppStateBloc extends Bloc<AppStateEvent, AppState> {
  AppStateBloc() : super(const AppState()) {
    on<LoadDeviceCapabilities>(_onLoadDeviceCapabilities);
    on<DeviceCapabilitiesLoaded>(_onDeviceCapabilitiesLoaded);
    on<DeviceCapabilitiesError>(_onDeviceCapabilitiesError);
    on<SetMeasurementMode>(_onSetMeasurementMode);
    on<SetCurrentFloorPlan>(_onSetCurrentFloorPlan);
    on<SetLoadingState>(_onSetLoadingState);
    on<SetErrorMessage>(_onSetErrorMessage);
    on<SetCurrentScreen>(_onSetCurrentScreen);
    on<SetProcessingStatus>(_onSetProcessingStatus);
  }

  Future<void> _onLoadDeviceCapabilities(
    LoadDeviceCapabilities event,
    Emitter<AppState> emit,
  ) async {
    emit(state.copyWith(isLoadingCapabilities: true, clearCapabilitiesError: true));
    
    try {
      final capabilities = await DeviceDetectionService.getDeviceCapabilities();
      add(DeviceCapabilitiesLoaded(capabilities));
    } catch (e) {
      add(DeviceCapabilitiesError(e.toString()));
    }
  }

  void _onDeviceCapabilitiesLoaded(
    DeviceCapabilitiesLoaded event,
    Emitter<AppState> emit,
  ) {
    // Automatically set measurement mode based on capabilities
    final measurementMode = _getRecommendedMeasurementMode(event.capabilities);
    
    emit(state.copyWith(
      deviceCapabilities: event.capabilities,
      measurementMode: measurementMode,
      isLoadingCapabilities: false,
      clearCapabilitiesError: true,
    ));
  }
  
  MeasurementMode _getRecommendedMeasurementMode(DeviceCapabilities capabilities) {
    // Determine best measurement mode based on device capabilities
    if (capabilities.supportsRoomPlan) {
      return MeasurementMode.roomPlan;
    } else if (capabilities.hasLiDAR) {
      return MeasurementMode.lidar;
    } else if (capabilities.hasDepthCamera) {
      return MeasurementMode.depthCamera;
    } else if (capabilities.hasARKit || capabilities.hasARCore) {
      return MeasurementMode.basicAR;
    } else {
      return MeasurementMode.photoProcessing;
    }
  }

  void _onDeviceCapabilitiesError(
    DeviceCapabilitiesError event,
    Emitter<AppState> emit,
  ) {
    emit(state.copyWith(
      isLoadingCapabilities: false,
      capabilitiesError: event.error,
    ));
  }

  void _onSetMeasurementMode(
    SetMeasurementMode event,
    Emitter<AppState> emit,
  ) {
    emit(state.copyWith(measurementMode: event.mode));
  }

  void _onSetCurrentFloorPlan(
    SetCurrentFloorPlan event,
    Emitter<AppState> emit,
  ) {
    emit(state.copyWith(currentFloorPlan: event.floorPlan));
  }

  void _onSetLoadingState(
    SetLoadingState event,
    Emitter<AppState> emit,
  ) {
    emit(state.copyWith(isLoading: event.isLoading));
  }

  void _onSetErrorMessage(
    SetErrorMessage event,
    Emitter<AppState> emit,
  ) {
    emit(state.copyWith(errorMessage: event.errorMessage));
  }

  void _onSetCurrentScreen(
    SetCurrentScreen event,
    Emitter<AppState> emit,
  ) {
    emit(state.copyWith(
      currentScreen: event.screen,
      isLoading: false,
    ));
  }

  void _onSetProcessingStatus(
    SetProcessingStatus event,
    Emitter<AppState> emit,
  ) {
    emit(state.copyWith(processingStatus: event.status));
  }
}
