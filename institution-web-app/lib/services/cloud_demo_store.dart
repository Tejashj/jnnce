


class CloudDemoStore {
  static final List<Map<String, dynamic>> _reps = [
    {
      'id': 'rep-001',
      'name': 'Vikram Malhotra',
      'email': 'vikram.malhotra@pharmalead.in',
      'role_type': 'MR_Rx',
      'territory_zone': 'Bengaluru, Karnataka',
      'specialty_tags': ['Oncology', 'Cardiology'],
      'active_lead_count': 6,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.46,
    },
    {
      'id': 'rep-002',
      'name': 'Priya Sengupta',
      'email': 'priya.sengupta@pharmalead.in',
      'role_type': 'MR_Rx',
      'territory_zone': 'Mumbai, Maharashtra',
      'specialty_tags': ['Endocrinology', 'Diabetology'],
      'active_lead_count': 5,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.44,
    },
    {
      'id': 'rep-003',
      'name': 'Arjun Verma',
      'email': 'arjun.verma@pharmalead.in',
      'role_type': 'MR_Rx',
      'territory_zone': 'Delhi NCR',
      'specialty_tags': ['Critical Care', 'Pulmonology'],
      'active_lead_count': 7,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.41,
    },
    {
      'id': 'rep-004',
      'name': 'Dr. Sneha Kulkarni',
      'email': 'sneha.kulkarni@pharmalead.in',
      'role_type': 'MR_Rx',
      'territory_zone': 'Pune, Maharashtra',
      'specialty_tags': ['Neurology', 'Psychiatry'],
      'active_lead_count': 4,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.49,
    },
    {
      'id': 'rep-005',
      'name': 'Karthik Nair',
      'email': 'karthik.nair@pharmalead.in',
      'role_type': 'MR_Rx',
      'territory_zone': 'Chennai, Tamil Nadu',
      'specialty_tags': ['Nephrology', 'Transplant'],
      'active_lead_count': 5,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.43,
    },
    {
      'id': 'rep-006',
      'name': 'Ananya Roy',
      'email': 'ananya.roy@pharmalead.in',
      'role_type': 'MR_Rx',
      'territory_zone': 'Kolkata, West Bengal',
      'specialty_tags': ['General Medicine'],
      'active_lead_count': 15,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.38,
    },
    {
      'id': 'rep-007',
      'name': 'Rohan Mehra',
      'email': 'rohan.mehra@pharmalead.in',
      'role_type': 'MR_Rx',
      'territory_zone': 'Hyderabad, Telangana',
      'specialty_tags': ['Cardiology'],
      'active_lead_count': 2,
      'max_capacity': 15,
      'is_available': false,
      'historical_win_rate': 0.40,
    },
    {
      'id': 'rep-008',
      'name': 'Meera Joshi',
      'email': 'meera.joshi@pharmalead.in',
      'role_type': 'Trade_OTC',
      'territory_zone': 'Bengaluru, Karnataka',
      'specialty_tags': ['Retail Pharmacy Chains'],
      'active_lead_count': 4,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.52,
    },
    {
      'id': 'rep-009',
      'name': 'Rajesh Patel',
      'email': 'rajesh.patel@pharmalead.in',
      'role_type': 'Trade_OTC',
      'territory_zone': 'Ahmedabad, Gujarat',
      'specialty_tags': ['Institutional Distributors'],
      'active_lead_count': 6,
      'max_capacity': 15,
      'is_available': true,
      'historical_win_rate': 0.47,
    },
    {
      'id': 'rep-010',
      'name': 'Devika Rao',
      'email': 'devika.rao@pharmalead.in',
      'role_type': 'Trade_OTC',
      'territory_zone': 'Mumbai, Maharashtra',
      'specialty_tags': ['Modern Trade & Wellness'],
      'active_lead_count': 3,
      'max_capacity': 15,
      'is_available': false,
      'historical_win_rate': 0.45,
    },
  ];

  static final List<Map<String, dynamic>> _products = [
    {'id': 'prod-1', 'sku_code': 'RX-ONCO-50', 'name': 'OncoMab 50mg Injection', 'composition': 'Trastuzumab 50mg', 'track_type': 'Rx', 'schedule_type': 'Schedule H', 'storage_condition': 'Cold Chain (2-8°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-2', 'sku_code': 'RX-CARD-10', 'name': 'CardioShield 10mg', 'composition': 'Rosuvastatin 10mg + Clopidogrel 75mg', 'track_type': 'Rx', 'schedule_type': 'Schedule H', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-3', 'sku_code': 'RX-DIAB-500', 'name': 'GlycoVance XR 500mg', 'composition': 'Empagliflozin 10mg + Metformin 500mg', 'track_type': 'Rx', 'schedule_type': 'Schedule H', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-4', 'sku_code': 'RX-NEUR-05', 'name': 'NeuroCalm 5mg', 'composition': 'Levetiracetam 500mg', 'track_type': 'Rx', 'schedule_type': 'Schedule H1', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-5', 'sku_code': 'RX-RENL-25', 'name': 'NephroGuard 25mg', 'composition': 'Finerenone 25mg', 'track_type': 'Rx', 'schedule_type': 'Schedule H', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-6', 'sku_code': 'RX-PEDI-125', 'name': 'PediCef 125mg/5mL Suspension', 'composition': 'Cefpodoxime 125mg', 'track_type': 'Rx', 'schedule_type': 'Schedule H', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-7', 'sku_code': 'OTC-PAIN-50', 'name': 'FlexiRelief Gel 50g', 'composition': 'Diclofenac 1% + Menthol 5%', 'track_type': 'OTC', 'schedule_type': 'OTC', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-8', 'sku_code': 'OTC-ORSL-200', 'name': 'HydroVital Electrolyte 200mL', 'composition': 'WHO ORS Citrate', 'track_type': 'OTC', 'schedule_type': 'OTC', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-9', 'sku_code': 'OTC-DERM-15', 'name': 'DermaBarrier Cream 15g', 'composition': 'Ceramide + Panthenol', 'track_type': 'OTC', 'schedule_type': 'OTC', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
    {'id': 'prod-10', 'sku_code': 'OTC-IMM-60', 'name': 'ImmunoZinc D3 Tabs', 'composition': 'Zinc 50mg + Cholecalciferol 2000IU', 'track_type': 'OTC', 'schedule_type': 'OTC', 'storage_condition': 'Ambient (15-25°C)', 'safety_verdict': 'Approved'},
  ];

  static final List<Map<String, dynamic>> _batches = [
    {'id': 'bat-1', 'batch_number': 'ONC-2026-CC1', 'sku_code': 'RX-ONCO-50', 'product_name': 'OncoMab 50mg Injection', 'stock_quantity': 85, 'expiry_date': '2027-09-30', 'fefo_status': 'Cold_Chain_Active', 'storage_condition': 'Cold Chain (2-8°C)', 'predicted_stockout_days': 18},
    {'id': 'bat-2', 'batch_number': 'CRD-2026-A04', 'sku_code': 'RX-CARD-10', 'product_name': 'CardioShield 10mg', 'stock_quantity': 640, 'expiry_date': '2028-04-15', 'fefo_status': 'Healthy', 'storage_condition': 'Ambient (15-25°C)', 'predicted_stockout_days': 64},
    {'id': 'bat-3', 'batch_number': 'DIA-2026-FE1', 'sku_code': 'RX-DIAB-500', 'product_name': 'GlycoVance XR 500mg', 'stock_quantity': 190, 'expiry_date': '2027-01-10', 'fefo_status': 'FEFO_Priority_Dispatch', 'storage_condition': 'Ambient (15-25°C)', 'predicted_stockout_days': 28},
    {'id': 'bat-4', 'batch_number': 'NEU-2026-LOW', 'sku_code': 'RX-NEUR-05', 'product_name': 'NeuroCalm 5mg', 'stock_quantity': 18, 'expiry_date': '2027-11-20', 'fefo_status': 'Low_Stock_Reorder', 'storage_condition': 'Ambient (15-25°C)', 'predicted_stockout_days': 4},
    {'id': 'bat-5', 'batch_number': 'REN-2026-EXP', 'sku_code': 'RX-RENL-25', 'product_name': 'NephroGuard 25mg', 'stock_quantity': 40, 'expiry_date': '2025-11-01', 'fefo_status': 'Expired_Blocked', 'storage_condition': 'Ambient (15-25°C)', 'predicted_stockout_days': 0},
    {'id': 'bat-6', 'batch_number': 'PED-2026-H02', 'sku_code': 'RX-PEDI-125', 'product_name': 'PediCef 125mg/5mL Suspension', 'stock_quantity': 420, 'expiry_date': '2028-02-28', 'fefo_status': 'Healthy', 'storage_condition': 'Ambient (15-25°C)', 'predicted_stockout_days': 45},
    {'id': 'bat-7', 'batch_number': 'OTC-2026-P09', 'sku_code': 'OTC-PAIN-50', 'product_name': 'FlexiRelief Gel 50g', 'stock_quantity': 950, 'expiry_date': '2028-08-30', 'fefo_status': 'Healthy', 'storage_condition': 'Ambient (15-25°C)', 'predicted_stockout_days': 72},
  ];

  static final List<Map<String, dynamic>> _leads = _buildLeads();

  static List<Map<String, dynamic>> _buildLeads() {
    final specs = [
      ('Manipal Hospital Old Airport', 'Dr. Arvind Rao', 'Hospital', 'Rx', 'Oncology', 'Bengaluru, Karnataka', 'Hot', 92.0, 'Vikram Malhotra', 780000.0),
      ('Apollo Hospitals Bannerghatta', 'Dr. Kavitha Nair', 'Hospital', 'Rx', 'Cardiology', 'Bengaluru, Karnataka', 'Hot', 89.0, 'Vikram Malhotra', 650000.0),
      ('Kokilaben Dhirubhai Ambani Hospital', 'Dr. Mehul Shah', 'Hospital', 'Rx', 'Endocrinology', 'Mumbai, Maharashtra', 'Hot', 86.0, 'Priya Sengupta', 850000.0),
      ('Max Super Speciality Saket', 'Dr. Ritu Khanna', 'Hospital', 'Rx', 'Critical Care', 'Delhi NCR', 'Hot', 84.0, 'Arjun Verma', 720000.0),
      ('Ruby Hall Clinic', 'Dr. Siddharth Joshi', 'Clinic', 'Rx', 'Neurology', 'Pune, Maharashtra', 'Warm', 75.0, 'Dr. Sneha Kulkarni', 340000.0),
      ('MIOT International', 'Dr. Prakashan M', 'Hospital', 'Rx', 'Nephrology', 'Chennai, Tamil Nadu', 'Hot', 81.0, 'Karthik Nair', 510000.0),
      ('AMRI Hospitals Dhakuria', 'Dr. Subhashis Sen', 'Hospital', 'Rx', 'General Medicine', 'Kolkata, West Bengal', 'Warm', 69.0, 'Ananya Roy', 290000.0),
      ('AIG Hospitals Gachibowli', 'Dr. Madhavi Reddy', 'Hospital', 'Rx', 'Cardiology', 'Hyderabad, Telangana', 'Warm', 72.0, 'Vikram Malhotra', 460000.0),
      ('Rainbow Children Hospital', 'Dr. Anjali Menon', 'Hospital', 'Rx', 'Pediatrics', 'Bengaluru, Karnataka', 'Warm', 74.0, 'Vikram Malhotra', 310000.0),
      ('MedPlus Pharmacy Hub Indiranagar', 'Suresh Kumar', 'Pharmacy', 'OTC', 'Retail Pharmacy Chains', 'Bengaluru, Karnataka', 'Hot', 83.0, 'Meera Joshi', 185000.0),
      ('Apollo Pharmacy Regional Depot', 'Neha Gupta', 'Pharmacy', 'OTC', 'Retail Pharmacy Chains', 'Mumbai, Maharashtra', 'Warm', 71.0, 'Rajesh Patel', 240000.0),
      ('Gujarat Bulk Pharma Distributors', 'Kiran Desai', 'Distributor', 'OTC', 'Institutional Distributors', 'Ahmedabad, Gujarat', 'Hot', 80.0, 'Rajesh Patel', 420000.0),
    ];

    return List.generate(specs.length, (i) {
      final s = specs[i];
      return {
        'id': 'lead-${i + 1}',
        'organization_name': s.$1,
        'full_name': s.$2,
        'organization_type': s.$3,
        'track_type': s.$4,
        'specialty': s.$5,
        'city_zone': s.$6,
        'priority': s.$7,
        'ml_score': s.$8,
        'rules_score': s.$8 - 4.0,
        'kol_influence_score': s.$4 == 'Rx' ? 78.0 : 42.0,
        'assigned_rep_name': s.$9,
        'estimated_value_inr': s.$10,
        'stage': i % 3 == 0 ? 'Proposal_Sent' : 'Discovery_Meeting',
        'status': 'Qualified',
        'enrichment_json': {
          'classification': {'entity_type': s.$3, 'confidence': 0.94},
          'potential': {'overall_score': s.$8, 'priority': s.$7, 'direct_score': s.$8 - 2, 'network_score': 82},
          'assignment': {'assigned_rep_name': s.$9, 'reconciled_with_org_roster': true},
          'next_action': {'action_type': 'OPD Visit', 'urgency': s.$7 == 'Hot' ? 'High' : 'Normal', 'talking_point': 'Share FEFO stock & clinical adherence brief.'},
          'opportunity_prediction': {'conversion_score': s.$8, 'loss_risk': s.$7 == 'Hot' ? 'Low' : 'Medium'},
        },
      };
    });
  }

  static final List<Map<String, dynamic>> _stockouts = [
    {'id': 'so-1', 'sku_code': 'RX-NEUR-05', 'product_name': 'NeuroCalm 5mg', 'city_zone': 'Bengaluru', 'severity': 'Critical', 'days_remaining': 4},
    {'id': 'so-2', 'sku_code': 'RX-ONCO-50', 'product_name': 'OncoMab 50mg Injection', 'city_zone': 'Mumbai', 'severity': 'High', 'days_remaining': 18},
    {'id': 'so-3', 'sku_code': 'RX-DIAB-500', 'product_name': 'GlycoVance XR 500mg', 'city_zone': 'Delhi NCR', 'severity': 'Warning', 'days_remaining': 28},
  ];

  static final List<Map<String, dynamic>> _complianceLogs = [
    {'id': 'cmp-1', 'action': 'UCPMP Sample Cap Check', 'verdict': 'Passed', 'actor': 'Vikram Malhotra', 'timestamp': '2026-12-01T07:10:00Z'},
    {'id': 'cmp-2', 'action': 'DMRA Claim Scan (CardioShield)', 'verdict': 'Passed', 'actor': 'GenAI Critic', 'timestamp': '2026-12-01T07:25:00Z'},
    {'id': 'cmp-3', 'action': 'Expired Batch Quarantine (REN-2026-EXP)', 'verdict': 'Blocked', 'actor': 'FEFO Engine', 'timestamp': '2026-12-01T07:40:00Z'},
  ];

  static Map<String, dynamic>? handleRequest(String path, String orgId) {
    if (path.contains('/api/dashboard/telemetry') || path.contains('/api/telemetry/kpis')) {
      final hot = _leads.where((l) => l['priority'] == 'Hot').length;
      final rx = _leads.where((l) => l['track_type'] == 'Rx').length;
      final otc = _leads.where((l) => l['track_type'] == 'OTC').length;
      return {
        'org_id': orgId,
        'total_leads': _leads.length,
        'hot_leads': hot,
        'rx_leads': rx,
        'otc_leads': otc,
        'conversion_rate': 0.46,
        'avg_assignment_time_seconds': 1.8,
        'leads_pending_assignment': 1,
        'sla_breaches': 0,
        'pipeline_value_inr': 5715000.0,
        'cloud_sync_fallback': true,
      };
    }
    if (path.contains('/api/leads')) {
      return {'org_id': orgId, 'count': _leads.length, 'leads': _leads};
    }
    if (path.contains('/api/reps')) {
      return {'org_id': orgId, 'count': _reps.length, 'reps': _reps};
    }
    if (path.contains('/api/products/scrutinize') || path.contains('/api/products/batch-register')) {
      return {
        'org_id': orgId,
        'total': 1,
        'registered_count': 1,
        'blocked_count': 0,
        'voice_summary': 'Cloud Sync 5-layer scrutiny complete: Approved with UCPMP & DMRA verification.',
        'reports': [
          {
            'sku': 'RX-DEMO-10',
            'name': 'CloudSync Scrutinized Medicine',
            'scrutiny_score': 94,
            'verdict': 'Approved',
            'blocks': <String>[],
            'warnings': <String>[],
            'voice_summary': 'Approved with score 94 out of 100.',
            'layers': {
              'composition_fdc': {'status': 'pass'},
              'regulatory_ucpmp_dmra': {'status': 'pass'},
              'demographic_safety': {'status': 'pass'},
              'portfolio_ddi': {'status': 'pass'},
              'stock_fefo_cold_chain': {'status': 'pass'},
            },
          }
        ],
      };
    }
    if (path.contains('/api/products')) {
      return {'org_id': orgId, 'count': _products.length, 'products': _products};
    }
    if (path.contains('/api/inventory')) {
      return {
        'org_id': orgId,
        'summary': {'total_batches': _batches.length, 'expiring_soon': 1, 'expired_blocked': 1, 'low_stock': 1},
        'batches': _batches,
      };
    }
    if (path.contains('/api/stockouts')) {
      return {'count': _stockouts.length, 'stockouts': _stockouts};
    }
    if (path.contains('/api/compliance')) {
      return {'count': _complianceLogs.length, 'logs': _complianceLogs};
    }
    if (path.contains('/api/analytics/kol-graph')) {
      return {
        'nodes': _leads.take(6).map((l) => {'id': l['id'], 'label': l['organization_name'], 'score': l['kol_influence_score']}).toList(),
        'edges': [
          {'source': 'Manipal Hospital Old Airport', 'target': 'Apollo Hospitals Bannerghatta', 'weight': 0.86},
          {'source': 'Kokilaben Dhirubhai Ambani Hospital', 'target': 'Ruby Hall Clinic', 'weight': 0.74},
        ],
      };
    }
    if (path.contains('/api/ml/deep-inference')) {
      return {
        'org_id': orgId,
        'tabular_dl': {'conversion_probability': 0.84, 'epistemic_uncertainty_pct': 2.8, 'ft_transformer_score': 85.4, 'xgboost_score': 82.1, 'mc_passes': 20},
        'gat_kol': {'mean_cascade_lift': 2.3, 'architecture': '2-Layer PyTorch GAT'},
        'conformal_gru': {'days_to_stockout_p10': 23.0, 'days_to_stockout_p50': 28.0, 'days_to_stockout_p90': 33.0},
      };
    }
    if (path.contains('/api/genai/generate')) {
      return {
        'org_id': orgId,
        'compliance_badge': 'UCPMP & DMRA Verified',
        'critic_rewrites_count': 0,
        'compliant_output':
            'Executive Territory Brief (Cloud Sync): Prioritize Manipal Hospital Old Airport (92% FT-Transformer score, 2.3x GAT KOL lift) and dispatch FEFO batch DIA-2026-FE1 (28d remaining).',
      };
    }
    if (path.contains('/api/workspace/populate')) {
      return {
        'org_id': orgId,
        'reps_ready': _reps.length,
        'products_ready': _products.length,
        'leads_total': _leads.length,
        'encounters_added': 8,
        'cloud_sync_fallback': true,
      };
    }
    if (path.contains('/health')) {
      return {'status': 'cloud_sync', 'database_mode': 'firestore', 'realtime_bus': 'firebase_firestore'};
    }
    return null;
  }
}
