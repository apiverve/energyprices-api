import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models.dart';

/// Validation rule for a parameter.
class ValidationRule {
  final String type;
  final bool required;
  final num? min;
  final num? max;
  final int? minLength;
  final int? maxLength;
  final String? format;
  final List<String>? enumValues;

  const ValidationRule({
    required this.type,
    required this.required,
    this.min,
    this.max,
    this.minLength,
    this.maxLength,
    this.format,
    this.enumValues,
  });
}

/// Exception thrown when parameter validation fails.
class EnergypricesValidationException implements Exception {
  final List<String> errors;

  EnergypricesValidationException(this.errors);

  @override
  String toString() => 'EnergypricesValidationException: ${errors.join("; ")}';
}

/// Format validation patterns.
final _formatPatterns = {
  'email': RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$'),
  'url': RegExp(r'^https?://.+'),
  'ip': RegExp(r'^(?:(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.){3}(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)$|^([0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}$'),
  'date': RegExp(r'^\d{4}-\d{2}-\d{2}$'),
  'hexColor': RegExp(r'^#?([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$'),
};

/// Energy Prices API client.
///
/// For more information, visit: https://apiverve.com/marketplace/energyprices?utm_source=dart&utm_medium=referral&utm_content=readme
///
/// Parameters:
/// * [benchmark] - Benchmark to price, or a comma-separated list (paid plans), or all. Defaults to wti. Ids: wti, brent, henryhub, gasoline_nyh, gasoline_gulf, rbob_la, ulsd_nyh, ulsd_gulf, carbdiesel_la, heatingoil, propane, jetfuel. Common names work too: crude or oil (wti), natural gas, natgas or henry hub (henryhub), gasoline (gasoline_nyh), diesel or ulsd (ulsd_nyh), heating oil, jet fuel or kerosene (jetfuel).
/// * [unit] - Unit to price per: barrel, gallon or liter for crude and refined products; mmbtu, therm or mwh for natural gas. Defaults to each benchmark's published unit.
/// * [date] - Date to look up (YYYY-MM-DD). Returns the close on that day, or the latest trading day before it. Omit for the latest close. [format: date]
/// * [history] - Include a price series ending at the returned date: daily closes or the last close of each week.
/// * [days] - Calendar days of history to include (1-3650). Daily history allows up to 366. Defaults to 30. [min: 1, max: 3650]
class EnergypricesClient {
  final String apiKey;
  final String baseUrl;
  final http.Client _httpClient;

  /// Validation rules for parameters.
  static final Map<String, ValidationRule> _validationRules = <String, ValidationRule>{
    'benchmark': ValidationRule(type: 'string', required: false),
    'unit': ValidationRule(type: 'string', required: false),
    'date': ValidationRule(type: 'string', required: false, format: 'date'),
    'history': ValidationRule(type: 'string', required: false),
    'days': ValidationRule(type: 'integer', required: false, min: 1, max: 3650),
  };

  EnergypricesClient(this.apiKey, {
    this.baseUrl = 'https://api.apiverve.com/v1/energyprices',
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  /// Validates parameters against defined rules.
  /// Throws [EnergypricesValidationException] if validation fails.
  void _validateParams(Map<String, dynamic> params) {
    final errors = <String>[];

    for (final entry in _validationRules.entries) {
      final paramName = entry.key;
      final rule = entry.value;
      final value = params[paramName];

      // Check required
      if (rule.required && (value == null || (value is String && value.isEmpty))) {
        errors.add('Required parameter [$paramName] is missing');
        continue;
      }

      if (value == null) continue;

      // Type-specific validation
      if (rule.type == 'integer' || rule.type == 'number') {
        final numValue = value is num ? value : num.tryParse(value.toString());
        if (numValue == null) {
          errors.add('Parameter [$paramName] must be a valid ${rule.type}');
          continue;
        }
        if (rule.min != null && numValue < rule.min!) {
          errors.add('Parameter [$paramName] must be at least ${rule.min}');
        }
        if (rule.max != null && numValue > rule.max!) {
          errors.add('Parameter [$paramName] must be at most ${rule.max}');
        }
      } else if (rule.type == 'string' && value is String) {
        if (rule.minLength != null && value.length < rule.minLength!) {
          errors.add('Parameter [$paramName] must be at least ${rule.minLength} characters');
        }
        if (rule.maxLength != null && value.length > rule.maxLength!) {
          errors.add('Parameter [$paramName] must be at most ${rule.maxLength} characters');
        }
        if (rule.format != null && _formatPatterns.containsKey(rule.format)) {
          if (!_formatPatterns[rule.format]!.hasMatch(value)) {
            errors.add('Parameter [$paramName] must be a valid ${rule.format}');
          }
        }
      }

      // Enum validation
      if (rule.enumValues != null && rule.enumValues!.isNotEmpty) {
        if (!rule.enumValues!.contains(value.toString())) {
          errors.add('Parameter [$paramName] must be one of: ${rule.enumValues!.join(", ")}');
        }
      }
    }

    if (errors.isNotEmpty) {
      throw EnergypricesValidationException(errors);
    }
  }

  /// Execute a request to the Energy Prices API.
  ///
  /// Parameters are validated before sending the request.
  Future<EnergypricesResponse> execute(Map<String, dynamic> params) async {
    // Validate parameters
    _validateParams(params);
    if (apiKey.isEmpty) {
      throw EnergypricesException('API key is required. Get your API key at: https://apiverve.com');
    }

    try {
      final uri = Uri.parse(baseUrl).replace(
        queryParameters: params.map((key, value) => MapEntry(key, value.toString())),
      );

      final response = await _httpClient.get(
        uri,
        headers: {
          'x-api-key': apiKey,
        },
      );

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        return EnergypricesResponse.fromJson(json);
      } else if (response.statusCode == 401) {
        throw EnergypricesException('Invalid API key');
      } else if (response.statusCode == 404) {
        throw EnergypricesException('Resource not found');
      } else {
        throw EnergypricesException('API error: ${response.statusCode}');
      }
    } catch (e) {
      if (e is EnergypricesException) rethrow;
      throw EnergypricesException('Request failed: $e');
    }
  }


  /// Close the HTTP client.
  void close() {
    _httpClient.close();
  }
}

/// Exception thrown by the Energy Prices API client.
class EnergypricesException implements Exception {
  final String message;

  EnergypricesException(this.message);

  @override
  String toString() => 'EnergypricesException: $message';
}
