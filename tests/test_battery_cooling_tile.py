import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'bin'))
from patch_battery_cooling_tile import patch_battery_cooling_tile

SAMPLE_SMALI = '''.class public Lc5/b;
.super Ljava/lang/Object;

.method public static c(Landroid/content/Context;)V
    .registers 8
    const-string p0, "com.oplus.battery/com.oplus.performance.GTModeTile"
    invoke-static {p0}, Landroid/content/ComponentName;->unflattenFromString(Ljava/lang/String;)Landroid/content/ComponentName;
    move-result-object p0
    if-eqz v3, :cond_gt_dis
    invoke-virtual {v2, p0, v6, v6}, Landroid/content/pm/PackageManager;->setComponentEnabledSetting(Landroid/content/ComponentName;II)V
    goto :goto_after_gt
    :cond_gt_dis
    invoke-virtual {v2, p0, v7, v6}, Landroid/content/pm/PackageManager;->setComponentEnabledSetting(Landroid/content/ComponentName;II)V
    :goto_after_gt

    const-string p0, "realme"
    sget-object v3, Landroid/os/Build;->BRAND:Ljava/lang/String;
    invoke-virtual {p0, v3}, Ljava/lang/String;->equalsIgnoreCase(Ljava/lang/String;)Z
    move-result p0
    if-eqz p0, :cond_e8
    const-string p0, "com.oplus.battery/com.oplus.powermanager.fuelgaue.PhoneCoolingTile"
    invoke-static {p0}, Landroid/content/ComponentName;->unflattenFromString(Ljava/lang/String;)Landroid/content/ComponentName;
    .line 219
    move-result-object p0
    .line 222
    sget-boolean v3, Lc5/b;->r:Z
    if-eqz v3, :cond_e5
    invoke-virtual {v2, p0, v6, v6}, Landroid/content/pm/PackageManager;->setComponentEnabledSetting(Landroid/content/ComponentName;II)V
    goto :goto_e8
    :cond_e5
    invoke-virtual {v2, p0, v7, v6}, Landroid/content/pm/PackageManager;->setComponentEnabledSetting(Landroid/content/ComponentName;II)V
    :cond_e8
    return-void
.end method
'''


class BatteryCoolingTilePatchTests(unittest.TestCase):
    def test_patches_missing_cooling_tile_branches_idempotently_and_keeps_gt_tile(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'AndroidManifest.xml').write_text(
                '<manifest package="com.oplus.battery"><application>'
                '<service android:name="com.oplus.performance.GTModeTile"/>'
                '</application></manifest>\n',
                encoding='utf-8',
            )
            smali_dir = root / 'smali' / 'c5'
            smali_dir.mkdir(parents=True)
            target = smali_dir / 'b.smali'
            target.write_text(SAMPLE_SMALI, encoding='utf-8')

            with contextlib.redirect_stdout(io.StringIO()):
                first = patch_battery_cooling_tile(root)
                after = target.read_text(encoding='utf-8')
                second = patch_battery_cooling_tile(root)

            self.assertEqual(first, 2)
            self.assertEqual(second, 0)
            self.assertEqual(after.count('->setComponentEnabledSetting('), 2)
            self.assertIn(':goto_after_gt', after)
            self.assertEqual(after.count('    nop'), 2)
            self.assertNotIn(':cond_e5\n    invoke-virtual', after)

    def test_noop_when_manifest_declares_cooling_tile(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'AndroidManifest.xml').write_text(
                '<manifest package="com.oplus.battery"><application>'
                '<service android:name="com.oplus.powermanager.fuelgaue.PhoneCoolingTile"/>'
                '</application></manifest>\n',
                encoding='utf-8',
            )
            target = root / 'b.smali'
            target.write_text(SAMPLE_SMALI, encoding='utf-8')

            self.assertEqual(patch_battery_cooling_tile(root), 0)
            self.assertEqual(target.read_text(encoding='utf-8'), SAMPLE_SMALI)

    def test_functions_sh_invokes_patch_battery_cooling_tile(self):
        functions_text = (ROOT / 'functions.sh').read_text(encoding='utf-8')
        self.assertIn('patch_battery_cooling_tile.py', functions_text)
