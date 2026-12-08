# Veilnest — business plan

**Positioning:** a calm, understandable desktop VPN for privacy-conscious consumers and remote workers who want one button, transparent server availability and a straightforward subscription. Competing on “cheapest VPN” or “more countries” is a bad starting point. Compete on reliability and simplicity, then choose a specific niche (e.g. Greek/European freelancers). Do not imply that a VPN makes someone anonymous or guarantees safety.

## Pricing hypothesis (not live Stripe prices)

| Plan | Monthly | Annual | Devices |
|---|---:|---:|---:|
| 7-day trial | €0 | — | 3 |
| Plus | €5.99 | €49.99 | 3 |
| Max | €8.99 | €74.99 | 8 |

Annual discounts ~30%; trial begins after verified signup with no card. Paid feature: continued access to operated WireGuard exit nodes after seven days. Both paid tiers use the same protocol; no artificial speed downgrade. Set matching Stripe prices, explain VAT and charge currency at checkout. Trial abuse is a risk and unlimited free bandwidth is not viable.

## Illustrative unit economics
Assumptions, not VPS or payment quotes: 3 nodes at €8/month = €24; Railway API/volume €10; email/support tooling €6; fixed €40/month. Assume Plus €5.99 incl. 24% VAT (illustrative Greek domestic treatment), net €4.83, payment fee €0.35, variable bandwidth/support €0.70, contribution €3.78/month. Break-even ceil(40/3.78)=11 monthly Plus users, before wages, chargebacks, acquisition, signing, taxes beyond VAT and unexpected egress. Annual Plus €49.99/12 = €4.17 gross; contribution roughly €2.50–€2.70/month under comparable assumptions; ~15–16 users. At 100 active Plus monthly subscribers fixed cost/user €0.40, variable €0.70 and payment fee €0.35, before VAT. Replace every assumption with provider invoices and measured usage. Heavy 100 GB/day users can consume up to ~3 TB/month; daily limits are sanity ceilings, not sustainable averages. Estimate bytes per active user, included provider transfer and overage before buying capacity. Avoid charging until tested. Reserve money for chargebacks and signing/security audit. If variable cost exceeds net subscription revenue, raise prices or change capacity/allowance rather than scaling a loss.

## Shipping and customers
MVP: one tested location first, then 2–3; Windows and macOS signed installers, account/device flows, reliable tunnel, DNS/IPv6 tests, safe kill switch/recovery, actual billing and support. Defer mobile, split tunneling, streaming guarantees, multi-hop, dedicated IPs, multi-tenant operations and large location catalogs. macOS kill switch, production installer, signing and security tests are still blockers, not deferred forever.

First 10: invite 10 trusted testers from a tech audience, with clear beta disclosure, collect crash/leak feedback and willingness to pay. First 100: a focused landing page showing the actual product, setup videos, referral waitlist, direct outreach to freelancers and small IT communities where permitted. Do not use customers from an employer's contact list without permission. Track activation (verified signup → successful handshake), 7-day trial conversion, 30-day retention, ticket rate, and contribution margin. Avoid paid ads until 10 genuine paying users and an acceptable support load. Main risks: trust and leaks, provider abuse suspension, legal compliance, chargebacks, bandwidth/egress, operating-system signing/driver compatibility, outages and crowded market.

**Highest-ROI next action:** deploy one Railway control plane and one Ubuntu node, prove a real signed Windows/macOS tunnel with independent leak tests and recovery, then invite ten testers. The product is not the Connect animation; it is an actual dependable tunnel.
