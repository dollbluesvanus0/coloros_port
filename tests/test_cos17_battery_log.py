import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'bin'))
from patch_cos17_battery_log import patch_battery_log

BATTERY_SMALI = '''.class public Lcom/android/server/OplusBatteryService;
.super Ljava/lang/Object;

.method private getDataFromHalByOldInterface(J)V
    .locals 3
    const-string/jumbo v2, "getDataFromHalByOldInterface"
    invoke-static {v1, v2}, Landroid/util/Slog;->e(Ljava/lang/String;Ljava/lang/String;)I
    const-string v2, "real error"
    invoke-static {v1, v2}, Landroid/util/Slog;->e(Ljava/lang/String;Ljava/lang/String;)I
    return-void
.end method

.method private setWirelessEnableTx(Ljava/lang/String;)V
    .locals 2
    const-string/jumbo v1, "getBroadcastDataFromHal: wirelessEnable is null"
    invoke-static {v0, v1}, Landroid/util/Slog;->e(Ljava/lang/String;Ljava/lang/String;)I
    return-void
.end method
'''

FEATURE_SMALI = '''.class public Lcom/android/server/OplusBatteryServiceFeature;
.super Ljava/lang/Object;

.method public getDeepSleepClustersSleepWake()Ljava/lang/String;
    .locals 5
    const-string v4, "ICharger getDeepSleepClustersSleepWake failed, err = "
    invoke-virtual {v3, v4}, Ljava/lang/StringBuilder;->append(Ljava/lang/String;)Ljava/lang/StringBuilder;
    move-result-object v3
    invoke-virtual {v3}, Ljava/lang/StringBuilder;->toString()Ljava/lang/String;
    move-result-object v3
    invoke-static {v2, v3}, Landroid/util/Slog;->e(Ljava/lang/String;Ljava/lang/String;)I
    return-object v0
.end method
'''


class BatteryLogPatchTests(unittest.TestCase):
    def test_silences_all_three_markers_idempotently_and_keeps_other_logs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bat = root / 'OplusBatteryService.smali'
            feat = root / 'OplusBatteryServiceFeature.smali'
            bat.write_text(BATTERY_SMALI, encoding='utf-8')
            feat.write_text(FEATURE_SMALI, encoding='utf-8')

            with contextlib.redirect_stdout(io.StringIO()):
                first = patch_battery_log(root)
                bat_after = bat.read_text(encoding='utf-8')
                feat_after = feat.read_text(encoding='utf-8')
                second = patch_battery_log(root)

            self.assertEqual(first, 3)
            self.assertEqual(second, 0)
            self.assertNotIn('wirelessEnable is null\n    invoke-static', bat_after)
            # Only the first Slog.e in getDataFromHalByOldInterface is silenced; subsequent Slog.e remains intact.
            self.assertEqual(bat_after.count('Landroid/util/Slog;->e('), 1)
            self.assertIn('"real error"\n    invoke-static {v1, v2}, Landroid/util/Slog;->e(', bat_after)
            self.assertNotIn('Landroid/util/Slog;->e(', feat_after)
            self.assertIn('    nop\n    return-object v0', feat_after)
            self.assertEqual(bat.read_text(encoding='utf-8'), bat_after)
            self.assertEqual(feat.read_text(encoding='utf-8'), feat_after)

    def test_missing_files_is_clean_noop(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(patch_battery_log(Path(tmp)), 0)
