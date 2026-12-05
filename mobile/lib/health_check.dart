import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';

Future<String> checkBackend() async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://10.0.2.2:5000/api/v1/health'),
    ).timeout(const Duration(seconds: 10));

    final response = await request.close()
        .timeout(const Duration(seconds: 10));
    final body = await response.transform(utf8.decoder).join()
        .timeout(const Duration(seconds: 10));

    return 'HTTP ${response.statusCode}\n$body';
  } finally {
    client.close(force: true);
  }
}

void main() {
  final result = checkBackend();

  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      appBar: AppBar(title: const Text('Backend Connection Test')),
      body: Center(
        child: FutureBuilder<String>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text('Error: ${snapshot.error}');
            }
            if (snapshot.hasData) {
              return Text(snapshot.data!);
            }
            return const CircularProgressIndicator();
          },
        ),
      ),
    ),
  ));
}