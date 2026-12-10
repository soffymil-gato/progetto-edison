<?php

declare(strict_types=1);

namespace App\Support;

use Database\Seeders\PreviewSeeder;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Log;
use RuntimeException;

/**
 * For hosting without a command line (free shared hosting of the preview):
 * applies migrations, permissions and demo accounts on the first request
 * after each deploy, instead of `php artisan migrate` and `edison:rbac-sync`.
 *
 * A deploy is identified by EDISON_DEPLOY_ID (written by the build). The last
 * applied id is kept in storage; a file lock makes sure that only one request
 * applies a deploy, while the others are told to retry.
 */
final class DeployMigrator
{
    /**
     * True when the database matches the deployed code (already, or now).
     * False when another request is applying the deploy right now.
     */
    public function applyIfPending(): bool
    {
        $deployId = config('edison.deploy_id');
        if (! is_string($deployId) || $deployId === '' || $this->appliedId() === $deployId) {
            return true;
        }

        $lock = fopen(self::lockPath(), 'c');
        if ($lock === false) {
            throw new RuntimeException('Cannot open the deploy lock file.');
        }

        try {
            if (! flock($lock, LOCK_EX | LOCK_NB)) {
                return false;
            }
            // Applied by another request while this one was waiting for the lock.
            if ($this->appliedId() === $deployId) {
                return true;
            }

            Artisan::call('migrate', ['--force' => true]);
            Artisan::call('edison:rbac-sync');
            if (config('edison.preview') === true && is_string(config('edison.preview_password'))) {
                Artisan::call('db:seed', ['--class' => PreviewSeeder::class, '--force' => true]);
            }

            file_put_contents(self::markerPath(), $deployId, LOCK_EX);
            Log::info('Deploy applied: migrations, permissions and demo accounts are up to date.', ['deploy_id' => $deployId]);

            return true;
        } finally {
            flock($lock, LOCK_UN);
            fclose($lock);
        }
    }

    public static function markerPath(): string
    {
        return storage_path('framework/deployed-id');
    }

    public static function lockPath(): string
    {
        return storage_path('framework/deploy.lock');
    }

    private function appliedId(): ?string
    {
        $applied = @file_get_contents(self::markerPath());

        return $applied === false ? null : trim($applied);
    }
}
