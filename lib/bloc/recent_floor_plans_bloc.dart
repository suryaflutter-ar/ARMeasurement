import 'package:flutter_bloc/flutter_bloc.dart';
import '../services/floor_plan_storage_service.dart';
import 'recent_floor_plans_event.dart';
import 'recent_floor_plans_state.dart';

class RecentFloorPlansBloc extends Bloc<RecentFloorPlansEvent, RecentFloorPlansState> {
  RecentFloorPlansBloc() : super(const RecentFloorPlansInitial()) {
    on<LoadRecentFloorPlans>(_onLoadRecentFloorPlans);
    on<RefreshRecentFloorPlans>(_onRefreshRecentFloorPlans);
  }

  Future<void> _onLoadRecentFloorPlans(
    LoadRecentFloorPlans event,
    Emitter<RecentFloorPlansState> emit,
  ) async {
    emit(const RecentFloorPlansLoading());
    
    try {
      final plans = await FloorPlanStorageService.getRecentFloorPlans();
      emit(RecentFloorPlansLoaded(plans));
    } catch (e) {
      emit(RecentFloorPlansError(e.toString()));
    }
  }

  Future<void> _onRefreshRecentFloorPlans(
    RefreshRecentFloorPlans event,
    Emitter<RecentFloorPlansState> emit,
  ) async {
    // If already loaded, keep showing current data while refreshing
    if (state is RecentFloorPlansLoaded) {
      final currentPlans = (state as RecentFloorPlansLoaded).plans;
      emit(RecentFloorPlansLoaded(currentPlans)); // Keep current data visible
    } else {
      emit(const RecentFloorPlansLoading());
    }
    
    try {
      final plans = await FloorPlanStorageService.getRecentFloorPlans();
      emit(RecentFloorPlansLoaded(plans));
    } catch (e) {
      emit(RecentFloorPlansError(e.toString()));
    }
  }
}

