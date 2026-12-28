# UI Form Rules

- Review the current Form View documentation and schema before editing a form.
- The schema is `https://schema.management.azure.com/schemas/2021-09-09/uiFormDefinition.schema.json`.
- The top-level key is `view`; deployment parameters are under `view.outputs.parameters`.
- A dropdown `defaultValue` matches its label, not its submitted value.
- Checkbox `defaultValue` works in the Portal, but the published Form View schema does not allow it.
  Compare schema failures with the baseline and report this discrepancy; do not remove a working
  default solely to satisfy the schema. Other schema failures still require investigation.
- Form View InfoBoxes require `options.style`: `Info`, `Warning`, `Error`,
  `None`, or `Success`. `Success` is maintainer-confirmed in the Portal and
  displays a green background with a check icon. Use it for best-practice and
  tip guidance, `Info` for neutral explanations, `Warning` for risks, and `Error`
  for blocking problems. The published Form View schema omits `Success`.
  The Managed Applications `options.icon` example is not valid for this form schema.
- Keep dependent publisher, offer, SKU API, transform, and default expressions gated together.
- Check `empty(<API control>)` before using `contains(<API control>, 'value')`.
  The control itself can be null on cold load. Compare `string(<API control>.value)` with `'null'`
  to distinguish an uninitialized response from a loaded empty array; do not export null as an ID.
  Subnet API conditions must check the selected VNet's ID, not just its containing object.
- Keep `ArmApiControl.request.path` nonempty even when its condition is false. Gate requests with
  `condition` and construct the relative path with `concat(...)`, as in the working main forms.
  Returning `''` for an inactive path caused live element-creation failures.
- API conditions must tolerate uninitialized optional controls. Guard prerequisite selection
  with `if(...)` and use `equals(<optional Boolean control>, true)` in logical functions,
  which require Boolean arguments rather than null. Test missing controls as well as defaults.
- Lambda bodies must be function calls or symbol references, not object literals (`=> {...}`).
  Construct grouped output objects with `parse(concat(...))`; serialize Boolean, array, and
  object values with `string(...)`, and quote raw string values in the constructed JSON,
  escaping backslashes before double quotes.
  Portal `string('alpha')` returns `'"alpha"'`: do not serialize known strings again before
  adding JSON quotes. Normalize intentionally empty string selections with `if(empty(...), '', ...)`.
  Use `decodeUriComponent('%5C')`, `decodeUriComponent('%5C%5C')`, and
  `decodeUriComponent('%5C%22')` for escape characters; bare backslash literals
  can escape their closing quotes in the Portal expression parser.
  Offline evaluators accepting object literals do not prove Portal compatibility.
- In an `EditableGrid`, use `$rowIndex` only in expression locations where the portal supports it.
- In an `EditableGrid`, do not rely on column `defaultValue` to populate new rows. Use placeholders
  for guidance and handle conditionally omitted values in the deployment contract.
- Avoid wrapping asynchronous API-control values in `coalesce(..., [])` when that prevents later
  population.
- Ensure `outputs` is in the schema-defined location; misplaced outputs can evaluate as blank
  without an obvious rendering error.
- Validate every form output against the Bicep parameter name and expected type.
- Incident guardrail (standard host pools): do not use complex expression-valued
  `TextBlock.options.text` for explanatory copy when it requires nested conditionals with quoted
  string branches. In this repo, that pattern caused Azure Portal runtime failure in
  `CustomHtmlField` with `text is not a function` even though JSON and schema validation passed.
- Prefer stable literal text for explanatory blocks. If context-specific wording is required,
  simplify to low-risk visibility toggles across multiple text blocks instead of computing one
  text string expression.
- Required verification after text-binding changes: run a live portal form render test through the
  affected step and confirm the section loads without `CustomHtmlField` errors. If portal
  authentication is unavailable, report the test as blocked rather than treating static checks as
  equivalent.

Example - avoid:

```json
"text": "[if(equals(steps('x').y, 'A'), 'Long quoted string A', 'Long quoted string B')]"
```

Example - preferred:

```json
"text": "Default permissions grant Authenticated Users full access. Optionally restrict access to selected groups."
```
