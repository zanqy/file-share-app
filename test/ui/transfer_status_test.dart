import 'package:fileshareapp/core/progress.dart';
import 'package:fileshareapp/theme/appTheme.dart';
import 'package:fileshareapp/ui/transfer_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows percentage, confirmed bytes, speed, and eta', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: TransferStatusView(
            state: TransferState.transferring,
            fileName: 'foto.jpg',
            progress: TransferProgress(
              totalBytes: 1000,
              receivedBytes: 450,
              speedBps: 200,
              etaSeconds: 2.75,
            ),
          ),
        ),
      ),
    );

    expect(find.text('45%'), findsOneWidget);
    expect(find.text('Mengirim'), findsOneWidget);
    expect(find.text('foto.jpg'), findsOneWidget);
    expect(find.textContaining('terkonfirmasi'), findsOneWidget);
    expect(find.textContaining('Kecepatan'), findsOneWidget);
    expect(find.textContaining('Sisa'), findsOneWidget);
  });

  testWidgets('shows completed and failed labels', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: TransferStatusView(state: TransferState.completed),
        ),
      ),
    );

    expect(find.text('Terkirim.'), findsOneWidget);
    expect(find.text('Dikonfirmasi penerima'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: TransferStatusView(
            state: TransferState.failed,
            message: 'koneksi putus',
          ),
        ),
      ),
    );

    expect(find.text('Gagal'), findsOneWidget);
    expect(find.text('koneksi putus'), findsOneWidget);
  });
}
