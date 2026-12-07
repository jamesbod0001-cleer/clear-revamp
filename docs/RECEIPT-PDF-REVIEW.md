# Receipt and statement PDF review — 14 November 2026

Cleer’s public website is **cleerpayments.com**. Source references, receipt/statement branding, link defaults, security copy and mobile associated-domain configuration use the owned domain. Testing links retain testing.cleerpayments.com.

Receipt changes:
- A4 layout with repeated headers, reserved footer space and automatic page breaks.
- Descriptions and refund details wrap and continue across pages without losing content or splitting ordinary words between continuation rows.
- Separate buyer/seller names, readable totals and consistent spacing.
- Two decimal places retain kobo. PDFs use the ISO `NGN` label because the bundled brand font does not reliably render the naira glyph.
- Receipt timestamps explicitly use WAT. A cancelled agreement is labelled cancelled rather than automatically claiming a refund succeeded.
- Preview failures can be retried, and print errors are handled.

Monthly statement changes:
- Row heights follow wrapped descriptions; continuation fragments paginate.
- Footer positioning avoids PDFKit creating extra blank pages.
- Embedded fonts, NGN values and two decimal places match receipt formatting. Missing font URL settings default to the verified published Cleer app fonts, while explicit font URLs remain supported.

Validation:
- Customer regression suite: 159 passing tests, including generated receipt fixtures.
- Backend type checks and 320 tests pass (148 shared, 172 handler), including a statement pagination regression.
- MuPDF inspection: standard receipt 1 page; long receipt 5 pages; long statement 4 pages. All pages have content; text remains within page bounds; currency and owned-domain text are present. Sample receipt and statement pages were visually inspected.
- The testing web build contains no occurrence of the retired hostname. Existing analyzer style/deprecation notices remain; no analysis errors were reported.

Deployment scope: testing customer hosting and testing backend only. Main hosting/backend are preserved. Android/iOS associated-domain changes are source changes and require a new mobile release to reach installed apps. Previously downloaded PDF files remain unchanged; users must generate/download a fresh copy.

Testing deployment completed: customer hosting job **52** succeeded and its JavaScript hash matches the validated build. The final backend root stack is `UPDATE_COMPLETE`; the monthly-statement function updated successfully, has both font URLs configured to testing’s published assets, and both URLs returned valid TTF data. Statement sender/font configuration contains only owned-domain references. No statement email or paid transaction was sent as part of validation.
