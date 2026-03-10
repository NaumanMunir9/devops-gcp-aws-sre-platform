# Error Budget Guide

## What Is an Error Budget?

An error budget is the maximum amount of downtime or errors your SLO allows before you breach the target. It's the inverse of the SLO target.

For a **99.9% availability SLO** over a 30-day window:
- Total minutes in 30 days: **43,200**
- Allowed downtime: `43,200 × (1 - 0.999)` = **43.8 minutes/month**
- Every minute of complete outage burns 1 minute of budget
- A 1% error rate against 1,000 req/s burns budget proportionally

## Error Budget Status Dashboard

Track these metrics in Datadog → SLO page:

| Metric | Meaning | Action |
|---|---|---|
| Budget remaining: >50% | Healthy — invest in features | Ship features, experiments OK |
| Budget remaining: 10–50% | Caution — watch closely | Reliability focus, fewer risky deploys |
| Budget remaining: <10% | Warning — near breach | Feature freeze, reliability sprint |
| Budget remaining: 0% | Breach — SLO missed | Post-mortem, mandatory reliability sprint |

## Burn Rate Calculations

**Fast burn** — will exhaust budget in 2 hours:
```
burn_rate = 14.4×
evaluated_over = 1h window
monthly_budget = 43.8 min
time_to_exhaust = 43.8 / (43.8/30d × 14.4) = ~2.1h
→ P1 alert: page on-call immediately
```

**Slow burn** — will exhaust budget in ~5 days:
```
burn_rate = 6×
evaluated_over = 6h window
time_to_exhaust = 43.8 / (43.8/30d × 6) = ~5 days
→ P2 alert: investigate within 30 min
```

## Monthly Error Budget Review Checklist

Run this review on the 1st of each month:

```
□ Log into Datadog SLO page
□ Record remaining error budget for each SLO (screenshot)
□ Calculate total budget consumed: 100% - remaining%
□ List all incidents that consumed budget (link to postmortems)
□ Identify top 3 reliability risks for the coming month
□ Adjust feature-freeze threshold if needed (requires eng lead sign-off)
□ Update this table:
```

| Month | API Availability Budget Used | Notes |
|---|---|---|
| Mar 2026 | __%  | — |

## Feature Freeze Protocol

When `api-availability` SLO error budget remaining drops below **10%**:

1. Engineering Lead posts in #engineering: "Feature freeze active — error budget at X%"
2. No new production deploys for feature work until budget recovers
3. Reliability PRs are fast-tracked (short review cycle, direct merge)
4. Weekly budget review replaces monthly until recovery
5. Resume normal cadence when budget recovers above 25%

## SLO Amendment Process

Changing an SLO target requires:
1. Write a short ADR (Architecture Decision Record) explaining:
   - What the current target is and why it needs changing
   - What the new target will be
   - Business justification
2. Engineering Lead and at least one other senior engineer must approve
3. Update `slo/slo-definitions.yaml` and submit PR
4. Terraform will update Datadog monitors on `terraform apply`
5. **Never** change SLO monitor thresholds directly in the Datadog UI — they'll be overwritten on the next Terraform run
