"""
PharmaLead AI - 2-Layer PyTorch Graph Attention Network (GAT) for KOL & DDI Graphs.

Computes per-node `gat_influence_score`, `kol_cascade_lift` (predicted downstream
leads influenced), and top attention neighbor edges.
"""

from __future__ import annotations

from typing import Any

import torch
import torch.nn as nn
import torch.nn.functional as F


class _GATLayer(nn.Module):
    def __init__(self, in_dim: int, out_dim: int) -> None:
        super().__init__()
        self.W = nn.Linear(in_dim, out_dim, bias=False)
        self.a = nn.Linear(2 * out_dim, 1, bias=False)

    def forward(self, h: torch.Tensor, adj: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        wh = self.W(h)
        n = wh.shape[0]
        wh_i = wh.unsqueeze(1).expand(-1, n, -1)
        wh_j = wh.unsqueeze(0).expand(n, -1, -1)
        e = F.leaky_relu(self.a(torch.cat([wh_i, wh_j], dim=-1)).squeeze(-1), negative_slope=0.2)
        mask = (adj > 0).float()
        e_masked = e.masked_fill(mask == 0, -1e9)
        alpha = F.softmax(e_masked, dim=-1)
        out = F.elu(torch.matmul(alpha, wh))
        return out, alpha


class GraphAttentionNetwork(nn.Module):
    """2-layer PyTorch GAT over KOL referral & molecular DDI graphs."""

    def __init__(self, in_dim: int = 4, hidden_dim: int = 8, out_dim: int = 4) -> None:
        super().__init__()
        self.gat1 = _GATLayer(in_dim, hidden_dim)
        self.gat2 = _GATLayer(hidden_dim, out_dim)
        self.score_head = nn.Linear(out_dim, 1)

    def forward(self, x: torch.Tensor, adj: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        h1, _ = self.gat1(x, adj)
        h2, alpha2 = self.gat2(h1, adj)
        scores = torch.sigmoid(self.score_head(h2)).squeeze(-1) * 100.0
        return scores, alpha2


_GAT_MODEL = GraphAttentionNetwork()


def compute_gat_kol_influence(leads: list[dict[str, Any]]) -> dict[str, Any]:
    """Run 2-layer GAT over organization leads to compute influence & cascade lift."""
    if not leads:
        return {"nodes": [], "edges": [], "mean_cascade_lift": 0.0}

    n = min(len(leads), 25)
    sub = leads[:n]
    feats = []
    for l in sub:
        ml = float(l.get("ml_score") or 50.0) / 100.0
        kol = float(l.get("kol_influence_score") or 40.0) / 100.0
        rx = 1.0 if l.get("track_type") == "Rx" else 0.3
        hot = 1.0 if l.get("priority") == "Hot" else 0.5
        feats.append([ml, kol, rx, hot])

    x = torch.tensor(feats, dtype=torch.float32)
    adj = torch.eye(n, dtype=torch.float32)
    for i in range(n):
        for j in range(i + 1, n):
            same_city = str(sub[i].get("city_zone") or "").split(",")[0] == str(sub[j].get("city_zone") or "").split(",")[0]
            same_spec = str(sub[i].get("specialty") or "") == str(sub[j].get("specialty") or "")
            if same_city or same_spec:
                adj[i, j] = 1.0
                adj[j, i] = 1.0

    _GAT_MODEL.eval()
    with torch.no_grad():
        scores, alpha = _GAT_MODEL(x, adj)

    nodes_out: list[dict[str, Any]] = []
    edges_out: list[dict[str, Any]] = []
    for i in range(n):
        sc = round(float(scores[i].item()), 2)
        deg = int((adj[i].sum().item()) - 1)
        cascade_lift = round(max(0.5, deg * (sc / 100.0) * 1.4), 2)
        nodes_out.append({
            "lead_id": sub[i].get("id"),
            "organization_name": sub[i].get("organization_name") or sub[i].get("full_name"),
            "gat_influence_score": sc,
            "kol_cascade_lift": cascade_lift,
        })
        for j in range(n):
            if i != j and adj[i, j] > 0:
                w = round(float(alpha[i, j].item()), 3)
                if w >= 0.15:
                    edges_out.append({
                        "source": sub[i].get("organization_name") or f"Node-{i}",
                        "target": sub[j].get("organization_name") or f"Node-{j}",
                        "attention_weight": w,
                    })

    edges_out.sort(key=lambda e: e["attention_weight"], reverse=True)
    mean_lift = round(sum(nd["kol_cascade_lift"] for nd in nodes_out) / max(1, len(nodes_out)), 2)
    return {
        "nodes": nodes_out,
        "edges": edges_out[:15],
        "mean_cascade_lift": mean_lift,
        "architecture": "2-Layer PyTorch GAT",
    }
