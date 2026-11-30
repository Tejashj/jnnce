/**
 * PharmaLead AI - Local Dropzone File Parser & Row Validator.
 *
 * Parses CSV, Excel (.xlsx/.xls via `xlsx` if available), and detects OCR images.
 * Splits rows into `cleanRows` (ready for POST /api/leads/ingest-batch) and
 * `malformedRows` (surfaced in the Desktop Reconciliation Drawer).
 */

const fs = require("fs");
const path = require("path");

const IMAGE_EXTENSIONS = new Set([".jpg", ".jpeg", ".png", ".webp"]);
const SPREADSHEET_EXTENSIONS = new Set([".csv", ".xlsx", ".xls"]);

const FIELD_ALIASES = {
  full_name: ["full_name", "name", "doctor_name", "contact_name", "pharmacy_name", "lead_name"],
  organization_name: ["organization_name", "hospital", "clinic", "pharmacy", "distributor", "org_name", "account_name"],
  organization_type: ["organization_type", "org_type", "channel", "account_type"],
  track_type: ["track_type", "track", "segment"],
  specialty: ["specialty", "therapeutic_area", "department"],
  phone: ["phone", "mobile", "contact_no", "telephone"],
  email: ["email", "email_id", "mail"],
  medical_reg_no: ["medical_reg_no", "nmc_reg", "kmc_reg", "reg_no"],
  gst_drug_license: ["gst_drug_license", "gst", "drug_license", "dl_no"],
  city: ["city", "location"],
  city_zone: ["city_zone", "zone", "territory"],
  product_interest: ["product_interest", "sku", "product", "brand"],
  source: ["source", "lead_source"],
  lat: ["lat", "latitude"],
  lng: ["lng", "longitude"],
};

function parseCsvLine(line) {
  const result = [];
  let current = "";
  let inQuotes = false;

  for (let i = 0; i < line.length; i += 1) {
    const ch = line[i];
    if (ch === '"') {
      if (inQuotes && line[i + 1] === '"') {
        current += '"';
        i += 1;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch === "," && !inQuotes) {
      result.push(current.trim());
      current = "";
    } else {
      current += ch;
    }
  }
  result.push(current.trim());
  return result;
}

function parseCsvText(csvText) {
  const lines = csvText
    .replace(/\r\n/g, "\n")
    .replace(/\r/g, "\n")
    .split("\n")
    .filter((l) => l.trim().length > 0);

  if (lines.length < 2) {
    return [];
  }

  const headers = parseCsvLine(lines[0]).map((h) => h.toLowerCase().replace(/\s+/g, "_"));
  const rows = [];

  for (let i = 1; i < lines.length; i += 1) {
    const values = parseCsvLine(lines[i]);
    const rowObj = {};
    headers.forEach((hdr, idx) => {
      rowObj[hdr] = values[idx] !== undefined ? values[idx] : "";
    });
    rows.push(rowObj);
  }
  return rows;
}

function normalizeRowKeys(rawRow) {
  const lowered = {};
  for (const [k, v] of Object.entries(rawRow)) {
    lowered[String(k).trim().toLowerCase().replace(/\s+/g, "_")] =
      v === null || v === undefined ? "" : String(v).trim();
  }

  const mapped = {};
  for (const [targetKey, aliases] of Object.entries(FIELD_ALIASES)) {
    for (const alias of aliases) {
      if (lowered[alias] !== undefined && lowered[alias] !== "") {
        mapped[targetKey] = lowered[alias];
        break;
      }
    }
  }
  return mapped;
}

function validateAndNormalizeRows(rawRows, fileName) {
  const cleanRows = [];
  const malformedRows = [];

  rawRows.forEach((rawRow, idx) => {
    const rowNumber = idx + 2; // 1-indexed including header row
    const mapped = normalizeRowKeys(rawRow);
    const errors = [];

    if (!mapped.full_name && mapped.organization_name) {
      mapped.full_name = mapped.organization_name;
    }
    if (!mapped.full_name || mapped.full_name.length < 2) {
      errors.push("Missing required full_name / organization_name.");
    }

    if (mapped.email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(mapped.email)) {
      errors.push(`Invalid email format: ${mapped.email}`);
    }

    if (mapped.phone) {
      const digits = mapped.phone.replace(/\D/g, "");
      if (digits.length < 10) {
        errors.push(`Phone number has fewer than 10 digits: ${mapped.phone}`);
      }
    }

    if (mapped.track_type) {
      const t = mapped.track_type.toUpperCase();
      if (t === "RX") {
        mapped.track_type = "Rx";
      } else if (t === "OTC") {
        mapped.track_type = "OTC";
      } else {
        errors.push(`Invalid track_type '${mapped.track_type}' (expected Rx or OTC).`);
      }
    }

    if (mapped.lat !== undefined) {
      const latNum = Number(mapped.lat);
      if (Number.isNaN(latNum) || latNum < -90 || latNum > 90) {
        errors.push(`Invalid latitude: ${mapped.lat}`);
      } else {
        mapped.lat = latNum;
      }
    }

    if (mapped.lng !== undefined) {
      const lngNum = Number(mapped.lng);
      if (Number.isNaN(lngNum) || lngNum < -180 || lngNum > 180) {
        errors.push(`Invalid longitude: ${mapped.lng}`);
      } else {
        mapped.lng = lngNum;
      }
    }

    if (!mapped.source) {
      mapped.source = `Desktop_Dropzone:${fileName}`;
    }

    if (errors.length > 0) {
      malformedRows.push({
        rowNumber,
        fileName,
        raw: rawRow,
        errors,
      });
    } else {
      cleanRows.push(mapped);
    }
  });

  return { cleanRows, malformedRows };
}

function classifyDropzoneFile(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  if (IMAGE_EXTENSIONS.has(ext)) {
    return "ocr_image";
  }
  if (SPREADSHEET_EXTENSIONS.has(ext)) {
    return ext === ".csv" ? "csv" : "excel";
  }
  return "unsupported";
}

function parseDropzoneSpreadsheet(filePath) {
  const ext = path.extname(filePath).toLowerCase();
  const fileName = path.basename(filePath);
  let rawRows = [];

  if (ext === ".csv") {
    const content = fs.readFileSync(filePath, "utf-8");
    rawRows = parseCsvText(content);
  } else if (ext === ".xlsx" || ext === ".xls") {
    let XLSX;
    try {
      XLSX = require("xlsx");
    } catch {
      throw new Error("Excel parsing requires the 'xlsx' package. Run `npm install` inside desktop-app/.");
    }
    const workbook = XLSX.readFile(filePath);
    const firstSheet = workbook.SheetNames[0];
    if (firstSheet) {
      rawRows = XLSX.utils.sheet_to_json(workbook.Sheets[firstSheet], { defval: "" });
    }
  } else {
    throw new Error(`Unsupported spreadsheet extension: ${ext}`);
  }

  return validateAndNormalizeRows(rawRows, fileName);
}

module.exports = {
  IMAGE_EXTENSIONS,
  SPREADSHEET_EXTENSIONS,
  classifyDropzoneFile,
  parseCsvText,
  parseDropzoneSpreadsheet,
  validateAndNormalizeRows,
};
