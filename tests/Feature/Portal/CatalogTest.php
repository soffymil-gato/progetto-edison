<?php

declare(strict_types=1);

use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/*
| The company database is simulated with tables shaped like dbo.Articoli and
| dbo.GIACENZA (only the columns the adapter reads, plus price and supplier
| columns that must NEVER reach the customer area). They are created on the
| test connection, inside the test transaction.
*/
beforeEach(function (): void {
    config(['edison.catalog.enabled' => true, 'edison.catalog.connection' => config('database.default')]);

    Schema::create('Articoli', function (Blueprint $t): void {
        $t->integer('IDArticolo');
        $t->string('CodiceArt', 50);
        $t->string('EAN', 50)->nullable();
        $t->text('Descrizione');
        $t->text('Descrizione2')->nullable();
        $t->string('Modello', 50)->nullable();
        $t->string('PRODUTTORE', 60)->nullable();
        $t->string('REPARTO', 60)->nullable();
        $t->string('categoria', 50)->nullable();
        $t->string('Famiglia', 50)->nullable();
        $t->string('GruppoMerc', 50)->nullable();
        $t->string('UNMIS', 10)->nullable();
        $t->decimal('QtaxCartone', 18, 2)->nullable();
        $t->boolean('Annullato')->default(false);
        $t->decimal('PrezzoVen', 18, 2)->nullable();
        $t->decimal('PrezzoAcq', 18, 3)->nullable();
        $t->string('UltForn', 20)->nullable();
        $t->string('IvaVen', 10)->nullable();
    });
    Schema::create('GIACENZA', function (Blueprint $t): void {
        $t->integer('gia_id');
        $t->string('gia_articolo', 50);
        $t->decimal('gia_quantita', 18, 3);
        $t->decimal('gia_Accantonata', 18, 3)->nullable();
    });

    // Every row has the same columns (multi-row INSERT on SQL Server).
    $article = fn (int $id, string $code, string $description, array $extra = []): array => $extra + [
        'IDArticolo' => $id, 'CodiceArt' => $code, 'Descrizione' => $description, 'Famiglia' => 'ELETTRICO', 'EAN' => null, 'PRODUTTORE' => null,
        'UNMIS' => 'PZ', 'Annullato' => false, 'PrezzoVen' => 98765.43, 'PrezzoAcq' => 54321.987, 'UltForn' => 'FORN-RISERVATO', 'IvaVen' => '22',
    ];
    DB::table('Articoli')->insert([
        $article(1, 'CAV-001', 'Cavo unipolare 2,5 mm', ['EAN' => '8001234567890', 'PRODUTTORE' => 'Produttore Test']),
        $article(2, 'INT-002', 'Interruttore magnetotermico', ['Famiglia' => 'QUADRI']),
        $article(3, 'LAM-003', 'Lampada LED 10W', ['Annullato' => true]),
    ]);
    // Decimal quantities as strings: SQL Server infers the column type of a multi-row INSERT from the first row.
    DB::table('GIACENZA')->insert([
        ['gia_id' => 1, 'gia_articolo' => 'CAV-001', 'gia_quantita' => '100.000', 'gia_Accantonata' => '20.000'],
        ['gia_id' => 2, 'gia_articolo' => 'CAV-001', 'gia_quantita' => '50.500', 'gia_Accantonata' => null],
        ['gia_id' => 3, 'gia_articolo' => 'INT-002', 'gia_quantita' => '4.000', 'gia_Accantonata' => '4.000'],
    ]);
});

it('requires a customer login', function (): void {
    $this->get('/area-clienti/catalogo')->assertRedirect('/area-clienti/login');
});

it('lists every article with availability and without prices or suppliers', function (): void {
    $response = $this->actingAsCustomer($this->customer())->get('/area-clienti/catalogo')->assertOk();

    $response->assertInertia(fn ($page) => $page
        ->component('Portal/Catalog/Index')
        ->where('status', 'ok')
        ->has('articles.data', 3)
        ->where('articles.data.0.code', 'CAV-001')
        ->where('articles.data.0.available', '130.5')
        ->where('articles.data.0.isAvailable', true)
        ->where('articles.data.1.code', 'INT-002')
        ->where('articles.data.1.isAvailable', false)
        ->where('articles.data.2.cancelled', true)
        ->where('families', ['ELETTRICO', 'QUADRI']));

    $html = (string) $response->getContent();
    expect($html)->not->toContain('98765')->not->toContain('54321')->not->toContain('FORN-RISERVATO')
        ->not->toContain('PrezzoVen')->not->toContain('IvaVen');
});

it('filters by text, family and availability', function (): void {
    $customer = $this->customer();

    $this->actingAsCustomer($customer)->get('/area-clienti/catalogo?q=8001234')
        ->assertInertia(fn ($page) => $page->has('articles.data', 1)->where('articles.data.0.code', 'CAV-001'));

    $this->actingAsCustomer($customer)->get('/area-clienti/catalogo?famiglia=QUADRI')
        ->assertInertia(fn ($page) => $page->has('articles.data', 1)->where('articles.data.0.code', 'INT-002'));

    $this->actingAsCustomer($customer)->get('/area-clienti/catalogo?disponibili=1')
        ->assertInertia(fn ($page) => $page->has('articles.data', 1)->where('articles.data.0.code', 'CAV-001'));
});

it('shows the article sheet without prices', function (): void {
    $response = $this->actingAsCustomer($this->customer())->get('/area-clienti/catalogo/1')->assertOk();

    $response->assertInertia(fn ($page) => $page
        ->component('Portal/Catalog/Show')
        ->where('article.code', 'CAV-001')
        ->where('article.ean', '8001234567890')
        ->missing('article.PrezzoVen'));
    expect((string) $response->getContent())->not->toContain('98765')->not->toContain('FORN-RISERVATO');

    $this->actingAsCustomer($this->customer())->get('/area-clienti/catalogo/999')->assertNotFound();
});

it('says so when the company database is not configured', function (): void {
    config(['edison.catalog.enabled' => false]);
    $customer = $this->customer();

    $this->actingAsCustomer($customer)->get('/area-clienti/catalogo')
        ->assertInertia(fn ($page) => $page->where('status', 'not_configured')->where('articles', null));
    $this->actingAsCustomer($customer)->get('/area-clienti/catalogo/1')->assertNotFound();
    $this->actingAsCustomer($customer)->get('/area-clienti')
        ->assertInertia(fn ($page) => $page->where('catalogUrl', null));
});

it('degrades gracefully when the company database is unreachable', function (): void {
    Schema::drop('GIACENZA');

    $this->actingAsCustomer($this->customer())->get('/area-clienti/catalogo')->assertOk()
        ->assertInertia(fn ($page) => $page->where('status', 'unavailable')->where('articles', null));
});
