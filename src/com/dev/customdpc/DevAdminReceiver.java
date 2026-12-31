package com.dev.customdpc;

import android.app.admin.DeviceAdminReceiver;
import android.app.admin.DevicePolicyManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

/**
 * Profile Owner receiver for the headless DevDPC.
 *
 * <p>Provisioned via:
 * <pre>
 *   dpm set-profile-owner --user &lt;ID&gt; com.dev.customdpc/.DevAdminReceiver
 * </pre>
 * On provisioning completion the profile is named {@code "Dev Sandbox"}
 * and enabled via {@link DevicePolicyManager#setProfileEnabled(ComponentName)}.
 */
public class DevAdminReceiver extends DeviceAdminReceiver {

    private static final String TAG = "DevDPC";
    private static final String PROFILE_NAME = "Dev Sandbox";

    @Override
    public void onProfileProvisioningComplete(Context context, Intent intent) {
        super.onProfileProvisioningComplete(context, intent);
        Log.i(TAG, "onProfileProvisioningComplete: action="
                + (intent != null ? intent.getAction() : "null"));

        ComponentName admin = new ComponentName(context, DevAdminReceiver.class);
        DevicePolicyManager dpm =
                (DevicePolicyManager) context.getSystemService(Context.DEVICE_POLICY_SERVICE);
        if (dpm == null) {
            Log.e(TAG, "onProfileProvisioningComplete: DevicePolicyManager unavailable");
            return;
        }

        try {
            dpm.setProfileName(admin, PROFILE_NAME);
            Log.i(TAG, "setProfileName: " + PROFILE_NAME);
        } catch (SecurityException | IllegalArgumentException e) {
            Log.e(TAG, "setProfileName failed", e);
        }

        try {
            dpm.setProfileEnabled(admin);
            Log.i(TAG, "setProfileEnabled: ok");
        } catch (SecurityException | IllegalArgumentException e) {
            Log.e(TAG, "setProfileEnabled failed", e);
        }
    }

    @Override
    public void onEnabled(Context context, Intent intent) {
        super.onEnabled(context, intent);
        Log.i(TAG, "onEnabled");
    }

    @Override
    public void onDisabled(Context context, Intent intent) {
        super.onDisabled(context, intent);
        Log.i(TAG, "onDisabled");
    }

    @Override
    public void onPasswordChanged(Context context, Intent intent) {
        super.onPasswordChanged(context, intent);
        Log.i(TAG, "onPasswordChanged");
    }
}
