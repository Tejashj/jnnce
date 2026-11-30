class MalformedCsvRow {
  final int rowNumber;
  final String fileName;
  final Map<String, String> raw;
  final List<String> errors;

  const MalformedCsvRow({
    required this.rowNumber,
    required this.fileName,
    required this.raw,
    required this.errors,
  });
}

class CsvParseResult {
  final String fileName;
  final List<Map<String, dynamic>> cleanRows;
  final List<MalformedCsvRow> malformedRows;

  const CsvParseResult({
    required this.fileName,
    required this.cleanRows,
    required this.malformedRows,
  });
}

const Map<String, List<String>> _fieldAliases = {
  'full_name': ['full_name', 'name', 'doctor_name', 'contact_name', 'pharmacy_name', 'lead_name'],
  'organization_name': ['organization_name', 'hospital', 'clinic', 'pharmacy', 'distributor', 'org_name', 'account_name'],
  'organization_type': ['organization_type', 'org_type', 'channel', 'account_type'],
  'track_type': ['track_type', 'track', 'segment'],
  'specialty': ['specialty', 'therapeutic_area', 'department'],
  'phone': ['phone', 'mobile', 'contact_no', 'telephone'],
  'email': ['email', 'email_id', 'mail'],
  'medical_reg_no': ['medical_reg_no', 'nmc_reg', 'kmc_reg', 'reg_no'],
  'gst_drug_license': ['gst_drug_license', 'gst', 'drug_license', 'dl_no'],
  'city': ['city', 'location'],
  'city_zone': ['city_zone', 'zone', 'territory'],
  'product_interest': ['product_interest', 'sku', 'product', 'brand'],
  'source': ['source', 'lead_source'],
  'lat': ['lat', 'latitude'],
  'lng': ['lng', 'longitude'],
};

List<String> _parseCsvLine(String line) {
  final List<String> result = [];
  final StringBuffer current = StringBuffer();
  bool inQuotes = false;

  for (int i = 0; i < line.length; i++) {
    final String ch = line[i];
    if (ch == '"') {
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        current.write('"');
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch == ',' && !inQuotes) {
      result.add(current.toString().trim());
      current.clear();
    } else {
      current.write(ch);
    }
  }
  result.add(current.toString().trim());
  return result;
}

CsvParseResult parseAndValidateCsv(String csvText, String fileName) {
  final lines = csvText
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .toList();

  if (lines.length < 2) {
    return CsvParseResult(fileName: fileName, cleanRows: const [], malformedRows: const []);
  }

  final headers = _parseCsvLine(lines[0])
      .map((h) => h.toLowerCase().replaceAll(RegExp(r'\s+'), '_'))
      .toList();

  final List<Map<String, dynamic>> cleanRows = [];
  final List<MalformedCsvRow> malformedRows = [];

  for (int i = 1; i < lines.length; i++) {
    final values = _parseCsvLine(lines[i]);
    final Map<String, String> rawRow = {};
    for (int j = 0; j < headers.length; j++) {
      rawRow[headers[j]] = j < values.length ? values[j] : '';
    }

    final Map<String, dynamic> mapped = {};
    for (final entry in _fieldAliases.entries) {
      for (final alias in entry.value) {
        final val = rawRow[alias];
        if (val != null && val.isNotEmpty) {
          mapped[entry.key] = val;
          break;
        }
      }
    }

    final List<String> errors = [];
    if ((mapped['full_name'] == null || mapped['full_name'].toString().isEmpty) &&
        mapped['organization_name'] != null) {
      mapped['full_name'] = mapped['organization_name'];
    }
    if (mapped['full_name'] == null || mapped['full_name'].toString().trim().length < 2) {
      errors.add('Missing required full_name / organization_name.');
    }

    final email = mapped['email']?.toString();
    if (email != null && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      errors.add('Invalid email format: $email');
    }

    final phone = mapped['phone']?.toString();
    if (phone != null) {
      final digits = phone.replaceAll(RegExp(r'\D'), '');
      if (digits.length < 10) {
        errors.add('Phone number has fewer than 10 digits: $phone');
      }
    }

    final track = mapped['track_type']?.toString();
    if (track != null) {
      final upper = track.toUpperCase();
      if (upper == 'RX') {
        mapped['track_type'] = 'Rx';
      } else if (upper == 'OTC') {
        mapped['track_type'] = 'OTC';
      } else {
        errors.add("Invalid track_type '$track' (expected Rx or OTC).");
      }
    }

    if (mapped['lat'] != null) {
      final latNum = double.tryParse(mapped['lat'].toString());
      if (latNum == null || latNum < -90 || latNum > 90) {
        errors.add('Invalid latitude: ${mapped['lat']}');
      } else {
        mapped['lat'] = latNum;
      }
    }

    if (mapped['lng'] != null) {
      final lngNum = double.tryParse(mapped['lng'].toString());
      if (lngNum == null || lngNum < -180 || lngNum > 180) {
        errors.add('Invalid longitude: ${mapped['lng']}');
      } else {
        mapped['lng'] = lngNum;
      }
    }

    mapped['source'] ??= 'Flutter_Dropzone:$fileName';

    if (errors.isNotEmpty) {
      malformedRows.add(
        MalformedCsvRow(
          rowNumber: i + 1,
          fileName: fileName,
          raw: rawRow,
          errors: errors,
        ),
      );
    } else {
      cleanRows.add(mapped);
    }
  }

  return CsvParseResult(
    fileName: fileName,
    cleanRows: cleanRows,
    malformedRows: malformedRows,
  );
}
