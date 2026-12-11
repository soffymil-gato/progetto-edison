import { Boxes } from 'lucide-react';

import { Alert } from '@/design-system/Alert';
import { Card } from '@/design-system/Card';
import { type Column, DataTable } from '@/design-system/DataTable';
import { EmptyState } from '@/design-system/EmptyState';
import { Checkbox, Select } from '@/design-system/Input';
import { PageHeader } from '@/design-system/PageHeader';
import { Pagination } from '@/design-system/Pagination';
import { FilterBar } from '@/features/admin/FilterBar';
import { AppShell } from '@/layouts/AppShell';
import type { Paginated } from '@/lib/types';
import { useFilters } from '@/lib/useFilters';

import { Availability } from '@/features/portal/catalog/Availability';
import type { Article } from '@/features/portal/catalog/types';

type Row = Article & { showUrl: string };

type Props = {
    status: 'ok' | 'not_configured' | 'unavailable';
    articles: Paginated<Row> | null;
    families: string[];
    filters: { q: string; famiglia: string; disponibili: string };
    urls: { index: string };
};

export default function CatalogIndex({ status, articles, families, filters, urls }: Props) {
    const { values, set, reset, active } = useFilters(urls.index, filters);

    const columns: Column<Row>[] = [
        {
            key: 'code',
            header: 'Codice',
            cell: (a) => <span className="tabular font-medium whitespace-nowrap">{a.code}</span>,
        },
        {
            key: 'description',
            header: 'Articolo',
            cell: (a) => (
                <div className="min-w-0">
                    <p className="line-clamp-2 font-medium">{a.description}</p>
                    {(a.manufacturer || a.model) && (
                        <p className="truncate text-xs text-fg-muted">
                            {[a.manufacturer, a.model].filter(Boolean).join(' · ')}
                        </p>
                    )}
                </div>
            ),
        },
        {
            key: 'family',
            header: 'Famiglia',
            cell: (a) => <span className="text-fg-muted">{a.family ?? '—'}</span>,
            hideOnMobile: true,
        },
        { key: 'availability', header: 'Disponibilità', cell: (a) => <Availability article={a} /> },
    ];

    return (
        <AppShell title="Catalogo">
            <PageHeader
                title="Catalogo"
                description="Articoli e disponibilità aggiornati in tempo reale dal magazzino Edison."
            />

            {status === 'not_configured' && (
                <Alert tone="info" title="Catalogo non ancora collegato">
                    Il collegamento con il database aziendale non è configurato in questo ambiente.
                </Alert>
            )}
            {status === 'unavailable' && (
                <Alert tone="warning" title="Catalogo momentaneamente non disponibile">
                    Non è stato possibile leggere il catalogo. Riprova tra qualche minuto.
                </Alert>
            )}

            {articles && (
                <Card>
                    <FilterBar
                        search={values.q}
                        onSearch={(v) => set('q', v, true)}
                        searchLabel="Cerca per codice, descrizione, EAN, modello o produttore"
                        active={active}
                        onReset={reset}
                    >
                        <Select
                            value={values.famiglia}
                            onChange={(e) => set('famiglia', e.target.value)}
                            aria-label="Filtra per famiglia"
                            className="lg:w-52"
                        >
                            <option value="">Tutte le famiglie</option>
                            {families.map((f) => (
                                <option key={f} value={f}>
                                    {f}
                                </option>
                            ))}
                        </Select>
                        <label className="inline-flex items-center gap-2 text-sm whitespace-nowrap text-fg">
                            <Checkbox
                                checked={values.disponibili === '1'}
                                onChange={(e) => set('disponibili', e.target.checked ? '1' : '')}
                            />
                            Solo disponibili
                        </label>
                    </FilterBar>
                    <DataTable
                        caption="Articoli del catalogo"
                        columns={columns}
                        rows={articles.data}
                        rowKey={(a) => a.id}
                        rowHref={(a) => a.showUrl}
                        rowLabel={(a) => `articolo ${a.code}`}
                        empty={
                            <EmptyState
                                icon={<Boxes className="size-6" aria-hidden />}
                                title="Nessun articolo"
                                description={
                                    active
                                        ? 'Nessun risultato con questi filtri.'
                                        : 'Il catalogo non contiene articoli.'
                                }
                            />
                        }
                    />
                    <Pagination page={articles} noun="articoli" />
                </Card>
            )}
        </AppShell>
    );
}
