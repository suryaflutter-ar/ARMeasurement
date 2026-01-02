import 'package:equatable/equatable.dart';
import '../models/room_plan_api_item.dart';

class RoomPlansState extends Equatable {
  final List<RoomPlanApiItem> roomPlans;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasReachedMax;
  final String? nextCursor;
  final int limit;
  final String? errorMessage;

  const RoomPlansState({
    this.roomPlans = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasReachedMax = false,
    this.nextCursor,
    this.limit = 10,
    this.errorMessage,
  });

  RoomPlansState copyWith({
    List<RoomPlanApiItem>? roomPlans,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasReachedMax,
    String? nextCursor,
    bool clearNextCursor = false,
    int? limit,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return RoomPlansState(
      roomPlans: roomPlans ?? this.roomPlans,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasReachedMax: hasReachedMax ?? this.hasReachedMax,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      limit: limit ?? this.limit,
      errorMessage: clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        roomPlans,
        isLoading,
        isLoadingMore,
        hasReachedMax,
        nextCursor,
        limit,
        errorMessage,
      ];
}
