import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart'
    hide Response;
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  late Directory tempDir;
  late DioException Function(RequestOptions options) errorFactory;
  late int requestCount;
  late List<String> debugLogs;
  late Completer<void> requestStarted;
  late bool waitForCancel;
  final originalDebugPrint = debugPrint;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('piliplus-grpc-test-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    GStorage.setting = await Hive.openBox('setting');
    await GStorage.setting.putAll(<String, dynamic>{
      'enableHttp2': false,
      'retryCount': 2,
      'retryDelay': 10,
    });
    Request();
    Request.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requestCount++;
          if (!requestStarted.isCompleted) requestStarted.complete();
          if (waitForCancel) {
            options.cancelToken?.whenCancel.then((_) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.cancel,
                ),
              );
            });
          } else {
            handler.reject(errorFactory(options));
          }
        },
      ),
    );
  });

  setUp(() {
    requestCount = 0;
    debugLogs = <String>[];
    requestStarted = Completer<void>();
    waitForCancel = false;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) debugLogs.add(message);
    };
    errorFactory = (options) => DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response<void>(
        statusCode: 500,
        requestOptions: options,
      ),
    );
  });

  tearDown(() {
    debugPrint = originalDebugPrint;
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('cancel is not retried and does not enter the toast path', () async {
    final token = CancelToken();
    waitForCancel = true;

    final request = DmGrpc.dmSegMobile(
      cid: 1,
      segmentIndex: 1,
      cancelToken: token,
    );
    await requestStarted.future;
    token.cancel();
    final result = await request;

    expect(result, isA<Error>());
    expect(token.isCancelled, isTrue);
    expect(requestCount, 1, reason: 'cancel must not be retried');
    expect(
      debugLogs.where((log) => log.contains('ApiInterceptor')),
      isEmpty,
      reason: 'cancel must not call AccountManager.toast',
    );
  });

  test('real error still enters the toast path', () async {
    final token = CancelToken();
    final asyncErrors = <Object>[];
    LoadingState<DmSegMobileReply>? result;
    await runZonedGuarded<Future<void>>(
      () async {
        result = await DmGrpc.dmSegMobile(
          cid: 1,
          segmentIndex: 1,
          cancelToken: token,
        );
      },
      (error, stack) => asyncErrors.add(error),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(result, isA<Error>());
    expect(token.isCancelled, isFalse);
    expect(requestCount, 1, reason: 'badResponse is not a retryable error');
    expect(
      debugLogs.where((log) => log.contains('ApiInterceptor')),
      isNotEmpty,
      reason: 'real error must still call AccountManager.toast',
    );
  });
}
