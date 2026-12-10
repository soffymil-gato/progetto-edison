<?php

declare(strict_types=1);

use App\Domain\Content\PlaceholderScanner;
use App\Support\Like;
use App\Support\ServerKey;

it('escapes SQL Server LIKE wildcards', function (): void {
    expect(Like::contains('100%', 'sqlsrv'))->toBe('%100[%]%')
        ->and(Like::contains('a_b', 'sqlsrv'))->toBe('%a[_]b%')
        ->and(Like::contains('[x]', 'sqlsrv'))->toBe('%[[]x]%')
        ->and(Like::contains('abc', 'sqlite'))->toBe('%abc%');
});

it('generates the server key once and then keeps it', function (): void {
    $path = sys_get_temp_dir().'/edison-app-key-'.bin2hex(random_bytes(4));

    try {
        $first = ServerKey::load($path);

        expect($first)->toStartWith('base64:')
            ->and(base64_decode(substr($first, 7), true))->toHaveLength(32)
            ->and(ServerKey::load($path))->toBe($first)
            ->and(fileperms($path) & 0777)->toBe(0600);
    } finally {
        @unlink($path);
    }
});

it('refuses a damaged server key file instead of silently replacing it', function (): void {
    $path = sys_get_temp_dir().'/edison-app-key-'.bin2hex(random_bytes(4));
    file_put_contents($path, "base64:troppo-corta\n");

    try {
        expect(fn () => ServerKey::load($path))->toThrow(RuntimeException::class);
    } finally {
        @unlink($path);
    }
});

it('escapes MySQL LIKE wildcards with backslashes', function (): void {
    expect(Like::contains('100%', 'mysql'))->toBe('%100\\%%')
        ->and(Like::contains('a_b', 'mysql'))->toBe('%a\\_b%')
        ->and(Like::contains('c:\\x', 'mariadb'))->toBe('%c:\\\\x%');
});

it('finds placeholder content at any depth', function (): void {
    $paths = PlaceholderScanner::scan([
        'title' => 'Testo definitivo',
        'hero' => ['subtitle' => '[DA FORNIRE: sottotitolo]'],
        'items' => [['text' => 'ok'], ['text' => '[DA FORNIRE: testo]']],
    ]);

    expect($paths)->toBe(['hero.subtitle', 'items.1.text']);
});
