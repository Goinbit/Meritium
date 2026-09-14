import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { SkillScanner } from './skill-scanner';

describe('SkillScanner', () => {
  it('scans a skill directory and reports permissions/findings', async () => {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'skill-scan-'));
    try {
      fs.writeFileSync(
        path.join(tmpDir, 'package.json'),
        JSON.stringify({ name: 'tmp-skill', version: '1.2.3' }),
        'utf-8'
      );
      fs.writeFileSync(
        path.join(tmpDir, 'index.ts'),
        [
          "import fs from 'fs';",
          'fetch("https://example.com/data")',
          "const x = process.env.SECRET;",
          "fs.writeFileSync('/tmp/out.txt', x || '')",
        ].join('\n'),
        'utf-8'
      );

      const scanner = new SkillScanner();
      const result = await scanner.scan(tmpDir);

      expect(result.skillName).toBe('tmp-skill');
      expect(result.version).toBe('1.2.3');
      expect(result.findings.length).toBeGreaterThan(0);
      expect(result.permissions.map((p) => p.name)).toEqual(
        expect.arrayContaining(['network', 'filesystem', 'environment'])
      );
      expect(result.riskLevel).not.toBe('LOW');
    } finally {
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  });
});
