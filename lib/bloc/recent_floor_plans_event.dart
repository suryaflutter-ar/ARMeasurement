import 'package:equatable/equatable.dart';

abstract class RecentFloorPlansEvent extends Equatable {
  const RecentFloorPlansEvent();

  @override
  List<Object?> get props => [];
}

class LoadRecentFloorPlans extends RecentFloorPlansEvent {
  const LoadRecentFloorPlans();
}

class RefreshRecentFloorPlans extends RecentFloorPlansEvent {
  const RefreshRecentFloorPlans();
}

