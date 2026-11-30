const fs = require("fs");
const os = require("os");
const path = require("path");
const test = require("node:test");
const assert = require("node:assert/strict");

const {
  classifyDropzoneFile,
  parseCsvText,
  parseDropzoneSpreadsheet,
  validateAndNormalizeRows,
} = require("../dropzoneParser");

test("classifyDropzoneFile classifies spreadsheets and OCR images", () => {
  assert.equal(classifyDropzoneFile("hospital_leads.csv"), "csv");
  assert.equal(classifyDropzoneFile("distributor_sales.xlsx"), "excel");
  assert.equal(classifyDropzoneFile("visiting_card.jpg"), "ocr_image");
  assert.equal(classifyDropzoneFile("notes.txt"), "unsupported");
});

test("validateAndNormalizeRows separates clean and malformed rows", () => {
  const csv = [
    "doctor_name,hospital,track,specialty,phone,email",
    "Dr. Kavya Bhat,Manipal Hospital,rx,Cardiology,9845011223,kavya@manipal.org",
    ",Apollo Clinic,rx,Oncology,123,bad-email",
  ].join("\n");

  const parsed = parseCsvText(csv);
  const { cleanRows, malformedRows } = validateAndNormalizeRows(parsed, "test.csv");

  assert.equal(cleanRows.length, 1);
  assert.equal(cleanRows[0].full_name, "Dr. Kavya Bhat");
  assert.equal(cleanRows[0].track_type, "Rx");

  assert.equal(malformedRows.length, 1);
  assert.equal(malformedRows[0].rowNumber, 3);
  assert.ok(malformedRows[0].errors.length >= 2);
});

test("parseDropzoneSpreadsheet parses a temporary CSV file", () => {
  const tmpFile = path.join(os.tmpdir(), `pharmalead_test_${Date.now()}.csv`);
  fs.writeFileSync(
    tmpFile,
    "pharmacy_name,track,phone,city_zone\nMedPlus Koramangala,OTC,9900112233,Bengaluru_South\n",
    "utf-8"
  );
  try {
    const res = parseDropzoneSpreadsheet(tmpFile);
    assert.equal(res.cleanRows.length, 1);
    assert.equal(res.malformedRows.length, 0);
    assert.equal(res.cleanRows[0].track_type, "OTC");
  } finally {
    fs.unlinkSync(tmpFile);
  }
});

test("sample_dropzone demo files parse cleanly with expected clean and malformed counts", () => {
  const sampleDir = path.join(__dirname, "..", "sample_dropzone");
  const cardio = parseDropzoneSpreadsheet(path.join(sampleDir, "bengaluru_cardiology_conference.csv"));
  assert.equal(cardio.cleanRows.length, 10);
  assert.equal(cardio.malformedRows.length, 0);
  assert.ok(cardio.cleanRows.every((r) => r.track_type === "Rx" && Boolean(r.medical_reg_no)));

  const stockouts = parseDropzoneSpreadsheet(path.join(sampleDir, "indiranagar_pharmacy_stockouts.csv"));
  assert.equal(stockouts.cleanRows.length, 8);
  assert.equal(stockouts.malformedRows.length, 0);
  assert.ok(stockouts.cleanRows.every((r) => r.track_type === "OTC"));

  const erp = parseDropzoneSpreadsheet(path.join(sampleDir, "secondary_sales_erp_export.csv"));
  assert.equal(erp.cleanRows.length, 4);
  assert.equal(erp.malformedRows.length, 1);
});
