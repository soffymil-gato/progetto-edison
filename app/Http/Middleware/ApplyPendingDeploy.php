<?php

declare(strict_types=1);

namespace App\Http\Middleware;

use App\Support\DeployMigrator;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpKernel\Exception\HttpException;

/**
 * Hosting without a command line only (EDISON_AUTO_MIGRATE=true): brings the
 * database up to date on the first request after a deploy. While another
 * request is doing it, answers 503 with Retry-After.
 */
final class ApplyPendingDeploy
{
    public function __construct(private readonly DeployMigrator $migrator) {}

    public function handle(Request $request, Closure $next): Response
    {
        if (config('edison.auto_migrate') === true && ! $this->migrator->applyIfPending()) {
            throw new HttpException(503, 'Deploy in progress.', null, ['Retry-After' => '5']);
        }

        return $next($request);
    }
}
