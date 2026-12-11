<?php

declare(strict_types=1);

namespace App\Http\Controllers\Portal;

use App\Domain\Catalog\CatalogArticle;
use App\Domain\Catalog\LegacyCatalog;
use App\Http\Controllers\Controller;
use Illuminate\Database\QueryException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use Inertia\Inertia;
use Inertia\Response;
use PDOException;

/**
 * Company catalogue in the customer area: articles and availability read
 * live (read-only) from the company database. Prices are not shown.
 */
final class CatalogController extends Controller
{
    public function __construct(private readonly LegacyCatalog $catalog) {}

    public function index(Request $request): Response
    {
        $filters = $request->validate([
            'q' => ['nullable', 'string', 'max:100'],
            'famiglia' => ['nullable', 'string', 'max:50'],
            'disponibili' => ['nullable', 'in:1'],
        ]);

        $props = [
            'filters' => [
                'q' => $filters['q'] ?? '',
                'famiglia' => $filters['famiglia'] ?? '',
                'disponibili' => $filters['disponibili'] ?? '',
            ],
            'urls' => ['index' => route('portal.catalog.index')],
            'status' => 'ok',
            'articles' => null,
            'families' => [],
        ];

        if (! $this->catalog->enabled()) {
            return Inertia::render('Portal/Catalog/Index', ['status' => 'not_configured'] + $props);
        }

        try {
            $articles = $this->catalog->search([
                'q' => $filters['q'] ?? null,
                'famiglia' => $filters['famiglia'] ?? null,
                'disponibili' => ($filters['disponibili'] ?? null) === '1',
            ])->withQueryString()->through(fn (CatalogArticle $a): array => $a->toArray() + [
                'showUrl' => route('portal.catalog.show', $a->id),
            ]);

            return Inertia::render('Portal/Catalog/Index', [
                'articles' => $articles,
                'families' => $this->catalog->families(),
            ] + $props);
        } catch (QueryException|PDOException $e) {
            Log::error('Catalogo aziendale non raggiungibile', ['exception' => $e::class, 'code' => $e->getCode()]);

            return Inertia::render('Portal/Catalog/Index', ['status' => 'unavailable'] + $props);
        }
    }

    public function show(int $article): Response
    {
        abort_unless($this->catalog->enabled(), 404);

        $found = $this->catalog->find($article);
        abort_if($found === null, 404);

        return Inertia::render('Portal/Catalog/Show', [
            'article' => $found->toArray(),
            'urls' => ['index' => route('portal.catalog.index')],
        ]);
    }
}
