package com.dev.customdpc;

import android.app.admin.DevicePolicyManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

/**
 * Headless command entry point.
 *
 * <p>Controlled via {@code am broadcast} from User 0 to the Work Profile user:
 * <pre>
 *   am broadcast --user &lt;ID&gt; -n com.dev.customdpc/.CommandReceiver \
 *     --es cmd &lt;action&gt; --es pkg &lt;package&gt; [--es val &lt;value&gt;]
 * </pre>
 *
 * <p>Supported {@code cmd} values:
 * <ul>
 *   <li>{@code hide} — {@code dpm.setApplicationHidden(admin, pkg, true)}</li>
 *   <li>{@code unhide} — {@code dpm.setApplicationHidden(admin, pkg, false)}</li>
 *   <li>{@code block-uninstall} — {@code dpm.setUninstallBlocked(admin, pkg, true)}</li>
 *   <li>{@code unblock-uninstall} — {@code dpm.setUninstallBlocked(admin, pkg, false)}</li>
 *   <li>{@code netlog-on} — {@code dpm.setNetworkLoggingEnabled(admin, true)}</li>
 *   <li>{@code netlog-off} — {@code dpm.setNetworkLoggingEnabled(admin, false)}</li>
 *   <li>{@code wipe} — {@code dpm.wipeData(0)}</li>
 * </ul>
 *
 * <p>Results are logged with tag {@code "DevDPC"}.
 */
public class CommandReceiver extends BroadcastReceiver {

    private static final String TAG = "DevDPC";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) {
            Log.e(TAG, "onReceive: null intent");
            return;
        }

        String cmd = intent.getStringExtra("cmd");
        String pkg = intent.getStringExtra("pkg");
        String val = intent.getStringExtra("val");

        Log.i(TAG, "onReceive: cmd=" + cmd + " pkg=" + pkg + " val=" + val);

        if (cmd == null) {
            Log.e(TAG, "onReceive: missing required extra 'cmd'");
            return;
        }

        DevicePolicyManager dpm =
                (DevicePolicyManager) context.getSystemService(Context.DEVICE_POLICY_SERVICE);
        if (dpm == null) {
            Log.e(TAG, "onReceive: DevicePolicyManager unavailable");
            return;
        }

        ComponentName admin = new ComponentName(context, DevAdminReceiver.class);

        try {
            switch (cmd) {
                case "hide":
                    requirePkg(cmd, pkg);
                    dpm.setApplicationHidden(admin, pkg, true);
                    Log.i(TAG, "hide: " + pkg + " -> hidden=true");
                    break;

                case "unhide":
                    requirePkg(cmd, pkg);
                    dpm.setApplicationHidden(admin, pkg, false);
                    Log.i(TAG, "unhide: " + pkg + " -> hidden=false");
                    break;

                case "block-uninstall":
                    requirePkg(cmd, pkg);
                    dpm.setUninstallBlocked(admin, pkg, true);
                    Log.i(TAG, "block-uninstall: " + pkg + " -> blocked=true");
                    break;

                case "unblock-uninstall":
                    requirePkg(cmd, pkg);
                    dpm.setUninstallBlocked(admin, pkg, false);
                    Log.i(TAG, "unblock-uninstall: " + pkg + " -> blocked=false");
                    break;

                case "netlog-on":
                    dpm.setNetworkLoggingEnabled(admin, true);
                    Log.i(TAG, "netlog-on: enabled=true");
                    break;

                case "netlog-off":
                    dpm.setNetworkLoggingEnabled(admin, false);
                    Log.i(TAG, "netlog-off: enabled=false");
                    break;

                case "wipe":
                    dpm.wipeData(0);
                    Log.i(TAG, "wipe: wipeData(0) issued");
                    break;

                default:
                    Log.e(TAG, "onReceive: unknown cmd '" + cmd + "'");
                    break;
            }
        } catch (SecurityException e) {
            Log.e(TAG, "onReceive: SecurityException for cmd=" + cmd + " pkg=" + pkg, e);
        } catch (IllegalArgumentException e) {
            Log.e(TAG, "onReceive: IllegalArgumentException for cmd=" + cmd + " pkg=" + pkg, e);
        }
    }

    private static void requirePkg(String cmd, String pkg) {
        if (pkg == null || pkg.isEmpty()) {
            throw new IllegalArgumentException(
                    "cmd '" + cmd + "' requires non-empty extra 'pkg'");
        }
    }
}
