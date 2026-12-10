<?php

declare(strict_types=1);

use App\Support\DeployMigrator;
use Database\Seeders\PreviewSeeder;
use Illuminate\Support\Facades\Artisan;

beforeEach(function (): void {
    @unlink(DeployMigrator::markerPath());
    @unlink(DeployMigrator::lockPath());
});

afterEach(function (): void {
    @unlink(DeployMigrator::markerPath());
    @unlink(DeployMigrator::lockPath());
});

it('does nothing when automatic migrations are disabled', function (): void {
    config(['edison.auto_migrate' => false, 'edison.deploy_id' => 'deploy-1']);
    Artisan::shouldReceive('call')->never();

    $this->get('/up')->assertOk();

    expect(DeployMigrator::markerPath())->not->toBeFile();
});

it('applies migrations, permissions and demo accounts once per deploy', function (): void {
    config([
        'edison.auto_migrate' => true,
        'edison.deploy_id' => 'deploy-1',
        'edison.preview' => true,
        'edison.preview_password' => 'Password-demo-123',
    ]);
    Artisan::shouldReceive('call')->once()->with('migrate', ['--force' => true])->andReturn(0);
    Artisan::shouldReceive('call')->once()->with('edison:rbac-sync')->andReturn(0);
    Artisan::shouldReceive('call')->once()->with('db:seed', ['--class' => PreviewSeeder::class, '--force' => true])->andReturn(0);

    $this->get('/up')->assertOk();
    $this->get('/up')->assertOk();

    expect(file_get_contents(DeployMigrator::markerPath()))->toBe('deploy-1');
});

it('applies a new deploy again', function (): void {
    file_put_contents(DeployMigrator::markerPath(), 'deploy-1');
    config(['edison.auto_migrate' => true, 'edison.deploy_id' => 'deploy-2', 'edison.preview' => false]);
    Artisan::shouldReceive('call')->once()->with('migrate', ['--force' => true])->andReturn(0);
    Artisan::shouldReceive('call')->once()->with('edison:rbac-sync')->andReturn(0);

    $this->get('/up')->assertOk();

    expect(file_get_contents(DeployMigrator::markerPath()))->toBe('deploy-2');
});

it('never seeds demo accounts outside the preview', function (): void {
    config(['edison.auto_migrate' => true, 'edison.deploy_id' => 'deploy-1', 'edison.preview' => false]);
    Artisan::shouldReceive('call')->with('migrate', ['--force' => true])->andReturn(0);
    Artisan::shouldReceive('call')->with('edison:rbac-sync')->andReturn(0);
    Artisan::shouldReceive('call')->with('db:seed', Mockery::any())->never();

    $this->get('/up')->assertOk();
});

it('asks to retry while another request is applying the deploy', function (): void {
    config(['edison.auto_migrate' => true, 'edison.deploy_id' => 'deploy-1']);
    Artisan::shouldReceive('call')->never();

    $lock = fopen(DeployMigrator::lockPath(), 'c');
    flock($lock, LOCK_EX);

    try {
        $this->get('/up')->assertStatus(503)->assertHeader('Retry-After', '5');
    } finally {
        flock($lock, LOCK_UN);
        fclose($lock);
    }

    expect(DeployMigrator::markerPath())->not->toBeFile();
});

it('retries on the next request when applying the deploy fails', function (): void {
    config(['edison.auto_migrate' => true, 'edison.deploy_id' => 'deploy-1', 'edison.preview' => false]);
    Artisan::shouldReceive('call')->once()->with('migrate', ['--force' => true])->andThrow(new RuntimeException('database unavailable'));

    $this->get('/up')->assertStatus(500);

    expect(DeployMigrator::markerPath())->not->toBeFile();
});
