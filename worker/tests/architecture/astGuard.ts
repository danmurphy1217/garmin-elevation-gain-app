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

export interface ArchitectureViolation {
  file: string;
  rule: string;
  message: string;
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

function resolveTargetLayer(
  srcRoot: string,
  fromFile: string,
  specifier: string,
): LayerName | "external" | "unknown_internal" {
  if (!specifier.startsWith(".")) {
    return "external";
  }
  const resolved = path.resolve(path.dirname(fromFile), specifier);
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

  const specifiers = extractModuleSpecifiers(sourceFile);
  const allowedTargets = ALLOWED_LAYER_IMPORTS[layer];

  for (const specifier of specifiers) {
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
