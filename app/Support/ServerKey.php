<?php

declare(strict_types=1);

namespace App\Support;

use RuntimeException;

/**
 * Application key for hosting without a command line (EDISON_AUTO_MIGRATE):
 * generated once on the server and kept in storage, so it never travels
 * through the build, the CI or the deploy, and it survives every deploy.
 */
final class ServerKey
{
    public static function load(string $path): string
    {
        $key = self::read($path);
        if ($key !== null) {
            return $key;
        }

        // Exclusive creation: when two requests race, one writes and the other reads.
        $handle = @fopen($path, 'x');
        if ($handle !== false) {
            $key = 'base64:'.base64_encode(random_bytes(32));
            fwrite($handle, $key);
            fclose($handle);
            @chmod($path, 0600);

            return $key;
        }

        for ($attempt = 0; $attempt < 20; $attempt++) {
            usleep(50_000);
            $key = self::read($path);
            if ($key !== null) {
                return $key;
            }
        }

        throw new RuntimeException("Cannot read or create the application key in {$path}.");
    }

    private static function read(string $path): ?string
    {
        $key = @file_get_contents($path);
        if ($key === false) {
            return null;
        }
        $key = trim($key);

        return str_starts_with($key, 'base64:') && strlen((string) base64_decode(substr($key, 7), true)) === 32 ? $key : null;
    }
}
