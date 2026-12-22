import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kasa_app/app/kasa_app.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/sync/api_client.dart';

const String _apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://localhost:8080',
);

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final database = AppDatabase();
  Future<String?> Function() tokenReader = () async => null;

  final apiClient = KasaApiClient(
    baseUrl: _apiBaseUrl,
    tokenProvider: () => tokenReader(),
  );

  final controller = KasaController(
    db: database,
    apiClient: apiClient,
  );
  tokenReader = controller.readAccessToken;

  unawaited(controller.initialize());
  runApp(KasaApp(controller: controller));
}
