import 'package:flutter_client/data/local/account_store.dart';

/// Увійшов акаунт [id] (без Supabase).
class TestOwner extends AccountOwner {
  TestOwner([this.id = testOwner]);
  final String? id;

  @override
  String? build() => id;

  void become(String? next) => state = next;
}

const testOwner = 'aaaaaaaa-0000-4000-8000-000000000001';
