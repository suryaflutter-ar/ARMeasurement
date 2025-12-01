import 'package:equatable/equatable.dart';
import '../services/floor_plan_storage_service.dart';

abstract class RecentFloorPlansState extends Equatable {
  const RecentFloorPlansState();

  @override
  List<Object?> get props => [];
}

class RecentFloorPlansInitial extends RecentFloorPlansState {
  const RecentFloorPlansInitial();
}

class RecentFloorPlansLoading extends RecentFloorPlansState {
  const RecentFloorPlansLoading();
}

class RecentFloorPlansLoaded extends RecentFloorPlansState {
  final List<RecentFloorPlan> plans;

  const RecentFloorPlansLoaded(this.plans);

  @override
  List<Object?> get props => [plans];
}

class RecentFloorPlansError extends RecentFloorPlansState {
  final String message;

  const RecentFloorPlansError(this.message);

  @override
  List<Object?> get props => [message];
}

