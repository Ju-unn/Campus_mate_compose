import 'dart:async';

import 'package:campus_mate/common/failure.dart';
import 'package:campus_mate/common/result.dart';
import 'package:campus_mate/fortune/model/repository/fortune_repository_provider.dart';
import 'package:campus_mate/fortune/viewmodel/fortune_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../model/repository/fake_fortune_repository.dart';

void main() {
  late FakeFortuneRepository repository;
  late ProviderContainer container;

  setUp(() {
    repository = FakeFortuneRepository();
    container = ProviderContainer(overrides: [fortuneRepositoryProvider.overrideWithValue(repository)]);
    addTearDown(container.dispose);
    container.listen(fortuneViewModelProvider, (_, _) {});
  });

  FortuneViewModel viewModel() => container.read(fortuneViewModelProvider.notifier);
  FortuneState state() => container.read(fortuneViewModelProvider);

  test('load 성공이면 오늘을 채운다', () async {
    await viewModel().load();

    expect(state().today!.opened, isFalse);
    expect(state().failure, isNull);
  });

  test('load 실패면 failure 를 채우고 오늘은 비어 있다', () async {
    repository.todayResult = const FailureResult(NetworkFailure());

    await viewModel().load();

    expect(state().today, isNull);
    expect(state().failure, isA<NetworkFailure>());
  });

  test('open 을 연달아 불러도 저장소 open 은 한 번', () async {
    await viewModel().load();
    repository.holdOpen = Completer<void>();

    final first = viewModel().open();
    expect(state().opening, isTrue);
    unawaited(viewModel().open());
    repository.holdOpen!.complete();
    await first;

    expect(repository.openCalls, 1);
    expect(state().opening, isFalse);
    expect(state().today!.note, sampleNote);
    expect(state().today!.heartsGranted, 1);
  });

  test('open 실패면 failure 를 채우고 오늘은 그대로', () async {
    await viewModel().load();
    repository.openResult = const FailureResult(ServerUnavailableFailure());

    await viewModel().open();

    expect(state().failure, isA<ServerUnavailableFailure>());
    expect(state().today!.opened, isFalse);
    expect(state().opening, isFalse);
  });
}
