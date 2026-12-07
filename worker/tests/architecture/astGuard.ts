import path from "node:path";
import ts from "typescript";

export type LayerName = "api" | "services" | "core" | "providers" | "storage" | "contracts" | "root";

export const ALLOWED_LAYER_IMPORTS: Readonly<Record<LayerName, ReadonlySet<LayerName>>> = {
  root: new Set<LayerName>(["api"]),
  api: new Set<LayerName>(["api", "services", "contracts"]),
  services: new Set<LayerName>(["services", "core", "providers", "storage", "contracts"]),
  core: new Set<LayerName>(["core", "contracts"]),
  providers: new Set<LayerName>(["providers", "contracts"]),
  storage: new Set<LayerName>(["storage", "contracts"]),
  contracts: new Set<LayerName>(["contracts"]),
};

const KNOWN_LAYERS = new Set<string>([
  "api",
  "services",
  "core",
  "providers",
  "storage",
  "contracts",
]);

const BANNED_SUPPRESSION_PATTERNS = [
  /@ts-ignore\b/,
  /@ts-expect-error\b/,
  /eslint-disable\b/,
];

const BANNED_TEST_MODIFIERS = new Set<string>(["skip", "only", "todo"]);
const TEST_RUNNER_NAMES = new Set<string>(["describe", "it", "test", "suite"]);

export interface ArchitectureViolation {
  file: string;
  rule: string;
  message: string;
}

export interface SourceFileEntry {
  filePath: string;
  sourceText: string;
}

export function classifyLayer(srcRoot: string, filePath: string): LayerName | null {
  const rel = path.relative(srcRoot, filePath);
  const parts = rel.split(path.sep);
  if (parts.length === 1 && parts[0] === "index.ts") {
    return "root";
  }
  const top = parts[0];
  if (top && KNOWN_LAYERS.has(top)) {
    return top as LayerName;
  }
  return null;
}

function resolveInternalPath(srcRoot: string, fromFile: string, specifier: string): string | null {
  if (specifier.startsWith("@/")) {
    return path.resolve(srcRoot, specifier.slice(2));
  }
  if (specifier.startsWith(".")) {
    return path.resolve(path.dirname(fromFile), specifier);
  }
  return null;
}

function resolveTargetLayer(
  srcRoot: string,
  fromFile: string,
  specifier: string,
): LayerName | "external" | "unknown_internal" {
  const resolved = resolveInternalPath(srcRoot, fromFile, specifier);
  if (resolved === null) {
    return "external";
  }
  const rel = path.relative(srcRoot, resolved);
  if (rel.startsWith("..")) {
    return "unknown_internal";
  }
  const top = rel.split(path.sep)[0];
  if (!top) {
    return "unknown_internal";
  }
  if (top === "index" || top === "index.ts") {
    return "root";
  }
  if (KNOWN_LAYERS.has(top)) {
    return top as LayerName;
  }
  return "unknown_internal";
}

function extractModuleSpecifiers(sourceFile: ts.SourceFile): string[] {
  const specifiers: string[] = [];

  function visit(node: ts.Node): void {
    if (ts.isImportDeclaration(node) && ts.isStringLiteral(node.moduleSpecifier)) {
      specifiers.push(node.moduleSpecifier.text);
    } else if (
      ts.isExportDeclaration(node) &&
      node.moduleSpecifier &&
      ts.isStringLiteral(node.moduleSpecifier)
    ) {
      specifiers.push(node.moduleSpecifier.text);
    } else if (
      ts.isCallExpression(node) &&
      node.expression.kind === ts.SyntaxKind.ImportKeyword
    ) {
      const firstArg = node.arguments[0];
      if (firstArg && ts.isStringLiteral(firstArg)) {
        specifiers.push(firstArg.text);
      }
    }
    ts.forEachChild(node, visit);
  }

  visit(sourceFile);
  return specifiers;
}

function unwrapParens(expr: ts.Expression): ts.Expression {
  let current = expr;
  while (ts.isParenthesizedExpression(current)) {
    current = current.expression;
  }
  return current;
}

function checkNoDoubleCasts(
  sourceFile: ts.SourceFile,
  relFile: string,
  violations: ArchitectureViolation[],
): void {
  function visit(node: ts.Node): void {
    if (ts.isAsExpression(node)) {
      const inner = unwrapParens(node.expression);
      if (
        ts.isAsExpression(inner) &&
        inner.type.kind === ts.SyntaxKind.UnknownKeyword
      ) {
        violations.push({
          file: relFile,
          rule: "no-double-cast",
          message: 'Double cast "as unknown as ..." is banned; parse/validate with Zod or narrow properly.',
        });
      }
    }
    ts.forEachChild(node, visit);
  }

  visit(sourceFile);
}

const EQUALITY_OPERATORS = new Set<ts.SyntaxKind>([
  ts.SyntaxKind.EqualsEqualsEqualsToken,
  ts.SyntaxKind.ExclamationEqualsEqualsToken,
  ts.SyntaxKind.EqualsEqualsToken,
  ts.SyntaxKind.ExclamationEqualsToken,
]);

function isNonEmptyStringLiteral(node: ts.Expression): boolean {
  const expr = unwrapParens(node);
  return (
    (ts.isStringLiteral(expr) || ts.isNoSubstitutionTemplateLiteral(expr)) &&
    expr.text.length > 0
  );
}

function checkNoRawStringComparisons(
  sourceFile: ts.SourceFile,
  relFile: string,
  violations: ArchitectureViolation[],
): void {
  function visit(node: ts.Node): void {
    if (
      ts.isBinaryExpression(node) &&
      EQUALITY_OPERATORS.has(node.operatorToken.kind)
    ) {
      const left = unwrapParens(node.left);
      const right = unwrapParens(node.right);
      const involvesTypeOf = ts.isTypeOfExpression(left) || ts.isTypeOfExpression(right);
      if (!involvesTypeOf && (isNonEmptyStringLiteral(left) || isNonEmptyStringLiteral(right))) {
        const literal = isNonEmptyStringLiteral(left) ? left.getText(sourceFile) : right.getText(sourceFile);
        violations.push({
          file: relFile,
          rule: "no-raw-string-comparisons",
          message: `Raw string comparison against ${literal} is banned; use an enum or named constant.`,
        });
      }
    } else if (ts.isCaseClause(node) && isNonEmptyStringLiteral(node.expression)) {
      violations.push({
        file: relFile,
        rule: "no-raw-string-comparisons",
        message: `Raw string case ${node.expression.getText(sourceFile)} is banned; use an enum or named constant.`,
      });
    }
    ts.forEachChild(node, visit);
  }

  visit(sourceFile);
}

function checkCorePurity(
  sourceFile: ts.SourceFile,
  relFile: string,
  violations: ArchitectureViolation[],
): void {
  function visit(node: ts.Node): void {
    if (
      ts.isCallExpression(node) &&
      ts.isPropertyAccessExpression(node.expression) &&
      ts.isIdentifier(node.expression.expression) &&
      node.expression.expression.text === "Date" &&
      node.expression.name.text === "now"
    ) {
      violations.push({
        file: relFile,
        rule: "core-deterministic-clock",
        message: "core/ must not call Date.now(); pass an explicit clock timestamp instead.",
      });
    }

    if (
      ts.isNewExpression(node) &&
      ts.isIdentifier(node.expression) &&
      node.expression.text === "Date" &&
      (!node.arguments || node.arguments.length === 0)
    ) {
      violations.push({
        file: relFile,
        rule: "core-deterministic-clock",
        message: "core/ must not call new Date() without arguments; pass an explicit clock timestamp.",
      });
    }

    const isDirectFetch =
      ts.isCallExpression(node) &&
      ts.isIdentifier(node.expression) &&
      node.expression.text === "fetch";
    const isGlobalFetch =
      ts.isCallExpression(node) &&
      ts.isPropertyAccessExpression(node.expression) &&
      ts.isIdentifier(node.expression.expression) &&
      node.expression.expression.text === "globalThis" &&
      node.expression.name.text === "fetch";

    if (isDirectFetch || isGlobalFetch) {
      violations.push({
        file: relFile,
        rule: "core-no-io",
        message: "core/ must not call fetch(); keep network I/O inside providers/.",
      });
    }

    ts.forEachChild(node, visit);
  }

  visit(sourceFile);
}

export function analyzeSourceText(
  srcRoot: string,
  filePath: string,
  sourceText: string,
): ArchitectureViolation[] {
  const relFile = path.relative(srcRoot, filePath);
  const violations: ArchitectureViolation[] = [];
  const layer = classifyLayer(srcRoot, filePath);

  if (!layer) {
    violations.push({
      file: relFile,
      rule: "known-layer",
      message: `File is outside recognized layers (${Array.from(KNOWN_LAYERS).join(", ")}).`,
    });
    return violations;
  }

  for (const pattern of BANNED_SUPPRESSION_PATTERNS) {
    if (pattern.test(sourceText)) {
      violations.push({
        file: relFile,
        rule: "no-lint-or-type-suppressions",
        message: `Banned suppression directive matching ${pattern.source} found.`,
      });
    }
  }

  const sourceFile = ts.createSourceFile(
    filePath,
    sourceText,
    ts.ScriptTarget.ES2022,
    true,
    ts.ScriptKind.TS,
  );

  checkNoDoubleCasts(sourceFile, relFile, violations);
  checkNoRawStringComparisons(sourceFile, relFile, violations);

  const specifiers = extractModuleSpecifiers(sourceFile);
  const allowedTargets = ALLOWED_LAYER_IMPORTS[layer];

  for (const specifier of specifiers) {
    if (specifier.startsWith("..")) {
      violations.push({
        file: relFile,
        rule: "no-parent-relative-imports",
        message: `Use "@/*" alias instead of parent-relative import "${specifier}".`,
      });
    }

    if (layer === "core" && specifier.startsWith("node:")) {
      violations.push({
        file: relFile,
        rule: "core-no-io",
        message: `core/ must not import Node runtime module "${specifier}".`,
      });
      continue;
    }

    const target = resolveTargetLayer(srcRoot, filePath, specifier);
    if (target === "external") {
      continue;
    }
    if (target === "unknown_internal") {
      violations.push({
        file: relFile,
        rule: "layer-import-boundary",
        message: `Disallowed internal import "${specifier}" resolves outside known layers.`,
      });
      continue;
    }
    if (!allowedTargets.has(target)) {
      violations.push({
        file: relFile,
        rule: "layer-import-boundary",
        message: `Layer "${layer}" must not import layer "${target}" (via "${specifier}").`,
      });
    }
  }

  if (layer === "core") {
    checkCorePurity(sourceFile, relFile, violations);
  }

  return violations;
}

export function detectCircularImports(
  srcRoot: string,
  entries: readonly SourceFileEntry[],
): ArchitectureViolation[] {
  const normalizeModuleKey = (filePath: string): string => {
    const rel = path.relative(srcRoot, filePath);
    return rel.replace(/\.ts$/, "").replace(/\/index$/, "");
  };

  const graph = new Map<string, string[]>();
  const keyToRelFile = new Map<string, string>();

  for (const entry of entries) {
    const key = normalizeModuleKey(entry.filePath);
    keyToRelFile.set(key, path.relative(srcRoot, entry.filePath));
    const sourceFile = ts.createSourceFile(
      entry.filePath,
      entry.sourceText,
      ts.ScriptTarget.ES2022,
      true,
      ts.ScriptKind.TS,
    );

    const targets: string[] = [];
    for (const specifier of extractModuleSpecifiers(sourceFile)) {
      const resolved = resolveInternalPath(srcRoot, entry.filePath, specifier);
      if (resolved === null) {
        continue;
      }
      const rel = path.relative(srcRoot, resolved);
      if (!rel.startsWith("..")) {
        targets.push(rel.replace(/\.ts$/, "").replace(/\/index$/, ""));
      }
    }
    graph.set(key, targets);
  }

  const visited = new Set<string>();
  const inStack = new Set<string>();
  const stack: string[] = [];
  const reportedCycles = new Set<string>();
  const violations: ArchitectureViolation[] = [];

  function dfs(node: string): void {
    visited.add(node);
    inStack.add(node);
    stack.push(node);

    for (const neighbor of graph.get(node) ?? []) {
      if (!graph.has(neighbor)) {
        continue;
      }
      if (inStack.has(neighbor)) {
        const startIdx = stack.indexOf(neighbor);
        const cycle = [...stack.slice(startIdx), neighbor];
        const canonical = [...cycle.slice(0, -1)].sort().join("->");
        if (!reportedCycles.has(canonical)) {
          reportedCycles.add(canonical);
          violations.push({
            file: keyToRelFile.get(neighbor) ?? neighbor,
            rule: "no-circular-imports",
            message: `Circular import detected: ${cycle.join(" -> ")}`,
          });
        }
      } else if (!visited.has(neighbor)) {
        dfs(neighbor);
      }
    }

    stack.pop();
    inStack.delete(node);
  }

  for (const key of graph.keys()) {
    if (!visited.has(key)) {
      dfs(key);
    }
  }

  return violations;
}

export function analyzeTestSourceText(
  testsRoot: string,
  filePath: string,
  sourceText: string,
): ArchitectureViolation[] {
  const relFile = path.relative(testsRoot, filePath);
  const violations: ArchitectureViolation[] = [];
  const sourceFile = ts.createSourceFile(
    filePath,
    sourceText,
    ts.ScriptTarget.ES2022,
    true,
    ts.ScriptKind.TS,
  );

  for (const specifier of extractModuleSpecifiers(sourceFile)) {
    if (specifier.startsWith("..")) {
      violations.push({
        file: relFile,
        rule: "no-parent-relative-imports",
        message: `Use "@/*" or "@tests/*" alias instead of parent-relative import "${specifier}".`,
      });
    }
  }

  function visit(node: ts.Node): void {
    if (
      ts.isCallExpression(node) &&
      ts.isPropertyAccessExpression(node.expression) &&
      ts.isIdentifier(node.expression.expression) &&
      TEST_RUNNER_NAMES.has(node.expression.expression.text) &&
      BANNED_TEST_MODIFIERS.has(node.expression.name.text)
    ) {
      const target = `${node.expression.expression.text}.${node.expression.name.text}`;
      violations.push({
        file: relFile,
        rule: "no-skipped-or-focused-tests",
        message: `Banned test modifier "${target}()" found; fix or delete the test instead.`,
      });
    }
    ts.forEachChild(node, visit);
  }

  visit(sourceFile);
  return violations;
}
