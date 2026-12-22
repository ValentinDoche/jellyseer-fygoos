// Next.js (Turbopack) loads some packages through symlinks in
// .next/node_modules (react-<hash> -> the build's pnpm store). The package has
// another node_modules layout and no symlinks: point each link to the same
// package and version there, print "link<TAB>target" lines (relative to the
// app folder) for cmd/main, which creates them, and delete the links.
// Usage: node next-links.mjs <built sources> <folder with the shipped node_modules>
import fs from 'node:fs';
import path from 'node:path';

const [src, deps] = process.argv.slice(2).map((p) => fs.realpathSync(p));
const meta = (dir) => {
  try {
    return JSON.parse(fs.readFileSync(path.join(dir, 'package.json'), 'utf8'));
  } catch {
    return {};
  }
};

// Every shipped package: name@version -> folder, the least nested one first.
const shipped = new Map();
let level = [path.join(deps, 'node_modules')];
while (level.length) {
  const next = [];
  for (const nm of level) {
    for (const e of fs.readdirSync(nm)) {
      const dirs = e.startsWith('@') ? fs.readdirSync(path.join(nm, e)).map((s) => `${e}/${s}`) : [e];
      for (const name of dirs) {
        const dir = path.join(nm, name);
        const { version } = meta(dir);
        if (version && !shipped.has(`${name}@${version}`)) shipped.set(`${name}@${version}`, dir);
        if (fs.existsSync(path.join(dir, 'node_modules'))) next.push(path.join(dir, 'node_modules'));
      }
    }
  }
  level = next;
}

let missing = 0;
for (const e of fs.readdirSync(path.join(src, '.next'), { recursive: true, withFileTypes: true })) {
  if (!e.isSymbolicLink()) continue;
  const link = path.join(e.parentPath, e.name);
  const { name, version } = meta(fs.realpathSync(link));
  const dir = shipped.get(`${name}@${version}`);
  if (dir) {
    const inApp = path.relative(src, link);
    const target = path.relative(path.dirname(inApp), path.relative(deps, dir));
    console.log(`${inApp}\t${target}`);
  } else {
    console.error(`Not in the shipped node_modules: ${name}@${version} (${link})`);
    missing++;
  }
  fs.unlinkSync(link);
}
process.exit(missing ? 1 : 0);
