import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { JWT_BYPASS_CLASSES } from "./check-edge-auth-matrix.mjs";

/**
 * Після деплою: кожна функція з матриці є на сервері й має саме той захист входу, що записано в матриці.
 * CLI не оновлює функцію, код якої не змінився, тож успішний деплой сам собою цього не доводить.
 */
export function checkDeployedFunctions(text, matrix) {
  let functions;
  try {
    functions = JSON.parse(text).functions;
  } catch {
    throw new Error("Function list is not valid JSON.");
  }
  if (!Array.isArray(functions)) throw new Error("Function list has an unknown shape.");

  const deployed = new Map(functions.map((item) => [item?.slug, item]));
  const errors = [];
  for (const [name, authClass] of Object.entries(matrix)) {
    const item = deployed.get(name);
    const expected = !JWT_BYPASS_CLASSES.has(authClass);
    if (!item) errors.push(`${name} is not deployed`);
    else if (item.status !== "ACTIVE") errors.push(`${name} is ${item.status}, not ACTIVE`);
    else if (item.verify_jwt !== expected) {
      errors.push(`${name} has verify_jwt=${item.verify_jwt} on the server, ${authClass} needs ${expected}`);
    }
  }
  if (errors.length) throw new Error(errors.join("; "));
  return { checked: Object.keys(matrix).length, extra: [...deployed.keys()].filter((name) => !(name in matrix)) };
}

const currentFile = fileURLToPath(import.meta.url);
if (process.argv[1] && resolve(process.argv[1]) === currentFile) {
  const matrixPath = resolve(dirname(currentFile), "../../supabase/functions/auth-matrix.json");
  try {
    const { checked, extra } = checkDeployedFunctions(
      readFileSync(process.argv[2], "utf8"),
      JSON.parse(readFileSync(matrixPath, "utf8")).functions,
    );
    console.log(`${checked} functions are live with the login protection from the auth matrix`);
    if (extra.length) console.log(`::warning::On the server but not in the repository: ${extra.join(", ")}`);
  } catch (error) {
    console.log(`::error::${error.message}`);
    process.exitCode = 1;
  }
}
