import 'dart:convert';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'room_plans_event.dart';
import 'room_plans_state.dart';
import '../models/room_plan_api_item.dart';

class RoomPlansBloc extends Bloc<RoomPlansEvent, RoomPlansState> {
  static const String _baseUrl =
      'https://5olwwwcks8.execute-api.us-east-1.amazonaws.com/dev';
  static const String _apiKey = 'ntpnOdu7aD77e2VYRXTLe6orcf557LrK9ymz53Zp';

  RoomPlansBloc() : super(const RoomPlansState()) {
    on<FetchRoomPlans>(_onFetchRoomPlans);
    on<LoadMoreRoomPlans>(_onLoadMoreRoomPlans);
    on<RefreshRoomPlans>(_onRefreshRoomPlans);
    on<ResetRoomPlansState>(_onResetRoomPlansState);
  }

  Future<void> _onFetchRoomPlans(
    FetchRoomPlans event,
    Emitter<RoomPlansState> emit,
  ) async {
    emit(state.copyWith(
      isLoading: true,
      errorMessage: null,
      clearErrorMessage: true,
      hasReachedMax: false,
      clearNextCursor: true,
    ));

    final apiUrl = '$_baseUrl/getall_room_plan?limit=${state.limit}';
    print('📡 ========== GET ALL FLOOR PLANS API ==========');
    print('📡 URL: $apiUrl');
    print('📡 Method: GET');

    try {
      var request = http.Request(
        'GET',
        Uri.parse(apiUrl),
      );
      request.headers['X-Api-Key'] = _apiKey;
      http.StreamedResponse response = await request.send();

      print('📡 Status Code: ${response.statusCode}');

      if (response.statusCode == 200) {
        final responseBody = await response.stream.bytesToString();
        print('📡 Response Body: $responseBody');

        try {
          final jsonData = json.decode(responseBody);

          if (jsonData['status'] == true && jsonData['data'] != null) {
            final List<dynamic> data = jsonData['data'];
            final plans = _parseRoomPlans(data);

            // Get pagination info
            final pagination = jsonData['pagination'] as Map<String, dynamic>?;
            final nextCursor = pagination?['nextCursor']?.toString();

            print('📡 ✅ Successfully loaded ${plans.length} floor plans');
            print('📡 Next cursor: $nextCursor');
            print('📡 ========== END GET ALL FLOOR PLANS API ==========');

            emit(state.copyWith(
              roomPlans: plans,
              isLoading: false,
              nextCursor: nextCursor,
              hasReachedMax: nextCursor == null,
            ));
          } else {
            print('📡 ❌ API returned status: ${jsonData['status']}');
            emit(state.copyWith(
              errorMessage:
                  jsonData['message']?.toString() ?? 'Failed to load room plans',
              isLoading: false,
            ));
          }
        } catch (e) {
          print('📡 ❌ Error parsing JSON response: $e');
          emit(state.copyWith(
            errorMessage: 'Invalid response from server',
            isLoading: false,
          ));
        }
      } else {
        print('📡 ❌ Server error: ${response.statusCode}');
        emit(state.copyWith(
          errorMessage: 'Server error: ${response.statusCode}',
          isLoading: false,
        ));
      }
    } catch (e, stackTrace) {
      print('📡 ❌ Network error: $e');
      print('📡 Stack trace: $stackTrace');
      emit(state.copyWith(
        errorMessage:
            'Unable to connect to server. Please check your internet connection.',
        isLoading: false,
      ));
    }
  }

  Future<void> _onLoadMoreRoomPlans(
    LoadMoreRoomPlans event,
    Emitter<RoomPlansState> emit,
  ) async {
    // Don't load more if already loading, reached max, or no cursor
    if (state.isLoadingMore || state.hasReachedMax || state.isLoading) {
      return;
    }

    if (state.nextCursor == null) {
      emit(state.copyWith(hasReachedMax: true));
      return;
    }

    emit(state.copyWith(isLoadingMore: true));

    final apiUrl = '$_baseUrl/getall_room_plan?limit=${state.limit}&cursor=${state.nextCursor}';
    print('📡 ========== LOAD MORE FLOOR PLANS ==========');
    print('📡 URL: $apiUrl');

    try {
      var request = http.Request(
        'GET',
        Uri.parse(apiUrl),
      );
      request.headers['X-Api-Key'] = _apiKey;
      http.StreamedResponse response = await request.send();

      print('📡 Status Code: ${response.statusCode}');

      if (response.statusCode == 200) {
        final responseBody = await response.stream.bytesToString();

        try {
          final jsonData = json.decode(responseBody);

          if (jsonData['status'] == true && jsonData['data'] != null) {
            final List<dynamic> data = jsonData['data'];
            final newPlans = _parseRoomPlans(data);

            // Get pagination info
            final pagination = jsonData['pagination'] as Map<String, dynamic>?;
            final nextCursor = pagination?['nextCursor']?.toString();

            print('📡 ✅ Loaded ${newPlans.length} more floor plans');
            print('📡 Next cursor: $nextCursor');

            emit(state.copyWith(
              roomPlans: [...state.roomPlans, ...newPlans],
              isLoadingMore: false,
              nextCursor: nextCursor,
              hasReachedMax: nextCursor == null,
            ));
          } else {
            print('📡 ❌ API returned status: ${jsonData['status']}');
            emit(state.copyWith(
              isLoadingMore: false,
              hasReachedMax: true,
            ));
          }
        } catch (e) {
          print('📡 ❌ Error parsing JSON response: $e');
          emit(state.copyWith(isLoadingMore: false));
        }
      } else {
        print('📡 ❌ Server error: ${response.statusCode}');
        emit(state.copyWith(isLoadingMore: false));
      }
    } catch (e) {
      print('📡 ❌ Network error: $e');
      emit(state.copyWith(isLoadingMore: false));
    }
  }

  Future<void> _onRefreshRoomPlans(
    RefreshRoomPlans event,
    Emitter<RoomPlansState> emit,
  ) async {
    // Reset pagination on refresh
    emit(state.copyWith(
      isLoading: state.roomPlans.isEmpty,
      errorMessage: null,
      clearErrorMessage: true,
      hasReachedMax: false,
      clearNextCursor: true,
    ));

    final apiUrl = '$_baseUrl/getall_room_plan?limit=${state.limit}';
    print('📡 ========== REFRESH FLOOR PLANS ==========');
    print('📡 URL: $apiUrl');

    try {
      var request = http.Request(
        'GET',
        Uri.parse(apiUrl),
      );
      request.headers['X-Api-Key'] = _apiKey;
      http.StreamedResponse response = await request.send();

      if (response.statusCode == 200) {
        final responseBody = await response.stream.bytesToString();

        try {
          final jsonData = json.decode(responseBody);

          if (jsonData['status'] == true && jsonData['data'] != null) {
            final List<dynamic> data = jsonData['data'];
            final plans = _parseRoomPlans(data);

            // Get pagination info
            final pagination = jsonData['pagination'] as Map<String, dynamic>?;
            final nextCursor = pagination?['nextCursor']?.toString();

            print('📡 ✅ Refreshed with ${plans.length} floor plans');

            emit(state.copyWith(
              roomPlans: plans,
              isLoading: false,
              nextCursor: nextCursor,
              hasReachedMax: nextCursor == null,
            ));
          } else {
            final hasExistingData = state.roomPlans.isNotEmpty;
            emit(state.copyWith(
              errorMessage: hasExistingData
                  ? null
                  : (jsonData['message']?.toString() ?? 'Failed to load room plans'),
              isLoading: false,
              clearErrorMessage: hasExistingData,
            ));
          }
        } catch (e) {
          print('📡 ❌ Error parsing JSON response: $e');
          final hasExistingData = state.roomPlans.isNotEmpty;
          emit(state.copyWith(
            errorMessage: hasExistingData ? null : 'Invalid response from server',
            isLoading: false,
            clearErrorMessage: hasExistingData,
          ));
        }
      } else {
        final hasExistingData = state.roomPlans.isNotEmpty;
        emit(state.copyWith(
          errorMessage: hasExistingData ? null : 'Server error: ${response.statusCode}',
          isLoading: false,
          clearErrorMessage: hasExistingData,
        ));
      }
    } catch (e) {
      print('📡 ❌ Network error: $e');
      final hasExistingData = state.roomPlans.isNotEmpty;
      emit(state.copyWith(
        errorMessage: hasExistingData
            ? null
            : 'Unable to connect to server. Please check your internet connection.',
        isLoading: false,
        clearErrorMessage: hasExistingData,
      ));
    }
  }

  List<RoomPlanApiItem> _parseRoomPlans(List<dynamic> data) {
    return data
        .map((item) {
          try {
            return RoomPlanApiItem.fromJson(item as Map<String, dynamic>);
          } catch (e) {
            print('Error parsing room plan item: $e');
            return null;
          }
        })
        .whereType<RoomPlanApiItem>()
        .toList();
  }

  void _onResetRoomPlansState(
    ResetRoomPlansState event,
    Emitter<RoomPlansState> emit,
  ) {
    emit(const RoomPlansState());
  }
}
