<?php

declare(strict_types=1);

namespace App\Domain\Catalog;

use App\Support\Like;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\DatabaseManager;
use Illuminate\Database\Query\Builder;
use Illuminate\Pagination\LengthAwarePaginator;

/**
 * Read-only adapter on the company database (PortaleOrdini): articles and
 * stock. It is the only place of the platform that knows the company schema.
 *
 * - Columns are listed explicitly: purchase/sale prices, values, margins,
 *   price lists, VAT and suppliers are NEVER selected, so they cannot reach
 *   the customer area by mistake.
 * - Stock is the sum of GIACENZA.gia_quantita minus the reserved quantity
 *   (gia_Accantonata), matched on GIACENZA.gia_articolo = Articoli.CodiceArt.
 * - The database login must hold SELECT permissions only (see ADR 0002).
 */
final class LegacyCatalog
{
    /** Columns of dbo.Articoli that may be shown to customers. */
    private const ARTICLE_COLUMNS = [
        'a.IDArticolo',
        'a.CodiceArt',
        'a.EAN',
        'a.Descrizione',
        'a.Descrizione2',
        'a.Modello',
        'a.PRODUTTORE',
        'a.REPARTO',
        'a.categoria',
        'a.Famiglia',
        'a.GruppoMerc',
        'a.UNMIS',
        'a.QtaxCartone',
        'a.Annullato',
    ];

    public const PER_PAGE = 25;

    public function __construct(private readonly DatabaseManager $db) {}

    public function enabled(): bool
    {
        return (bool) config('edison.catalog.enabled');
    }

    /**
     * @param  array{q?: string|null, famiglia?: string|null, disponibili?: bool}  $filters
     * @return LengthAwarePaginator<int, CatalogArticle>
     */
    public function search(array $filters): LengthAwarePaginator
    {
        $connection = $this->connection();
        $driver = $connection->getDriverName();

        $query = $this->articles($connection)
            ->when($filters['q'] ?? null, function (Builder $q, string $term) use ($driver): void {
                $pattern = Like::contains($term, $driver);
                $q->where(fn (Builder $w) => $w
                    ->where('a.CodiceArt', 'like', $pattern)
                    ->orWhere('a.Descrizione', 'like', $pattern)
                    ->orWhere('a.EAN', 'like', $pattern)
                    ->orWhere('a.Modello', 'like', $pattern)
                    ->orWhere('a.PRODUTTORE', 'like', $pattern));
            })
            ->when($filters['famiglia'] ?? null, fn (Builder $q, string $famiglia) => $q->where('a.Famiglia', $famiglia))
            ->when($filters['disponibili'] ?? false, fn (Builder $q) => $q->where('g.disponibile', '>', 0))
            ->orderBy('a.Descrizione')
            ->orderBy('a.IDArticolo');

        $page = $query->paginate(self::PER_PAGE);
        assert($page instanceof LengthAwarePaginator);

        /** @var LengthAwarePaginator<int, CatalogArticle> */
        return $page->through(fn (object $row): CatalogArticle => CatalogArticle::fromRow($row));
    }

    public function find(int $id): ?CatalogArticle
    {
        $row = $this->articles($this->connection())->where('a.IDArticolo', $id)->first();

        return $row === null ? null : CatalogArticle::fromRow($row);
    }

    /** @return list<string> */
    public function families(): array
    {
        /** @var list<string> */
        return $this->connection()->table('Articoli')
            ->whereNotNull('Famiglia')
            ->where('Famiglia', '<>', '')
            ->distinct()
            ->orderBy('Famiglia')
            ->pluck('Famiglia')
            ->map(fn (mixed $value): string => trim((string) $value))
            ->unique()
            ->values()
            ->all();
    }

    private function articles(ConnectionInterface $connection): Builder
    {
        $stock = $connection->table('GIACENZA')
            ->selectRaw('gia_articolo, SUM(gia_quantita - COALESCE(gia_Accantonata, 0)) AS disponibile')
            ->groupBy('gia_articolo');

        return $connection->table('Articoli as a')
            ->leftJoinSub($stock, 'g', 'g.gia_articolo', '=', 'a.CodiceArt')
            ->select([...self::ARTICLE_COLUMNS, 'g.disponibile']);
    }

    private function connection(): ConnectionInterface
    {
        return $this->db->connection((string) config('edison.catalog.connection'));
    }
}
