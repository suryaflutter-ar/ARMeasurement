import 'package:equatable/equatable.dart';

abstract class RoomPlansEvent extends Equatable {
  const RoomPlansEvent();

  @override
  List<Object?> get props => [];
}

class FetchRoomPlans extends RoomPlansEvent {
  const FetchRoomPlans();
}

class LoadMoreRoomPlans extends RoomPlansEvent {
  const LoadMoreRoomPlans();
}

class RefreshRoomPlans extends RoomPlansEvent {
  const RefreshRoomPlans();
}

class ResetRoomPlansState extends RoomPlansEvent {
  const ResetRoomPlansState();
}
