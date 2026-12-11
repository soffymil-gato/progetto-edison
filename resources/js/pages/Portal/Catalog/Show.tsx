import { Card, CardBody, CardHeader } from '@/design-system/Card';
import { DescriptionList } from '@/design-system/DescriptionList';
import { PageHeader } from '@/design-system/PageHeader';
import { AppShell } from '@/layouts/AppShell';
import { formatNumber } from '@/lib/format';

import { Availability } from '@/features/portal/catalog/Availability';
import type { Article } from '@/features/portal/catalog/types';

type Props = { article: Article; urls: { index: string } };

export default function CatalogShow({ article, urls }: Props) {
    const optional = (term: string, value: string | null) => (value ? [{ term, value }] : []);

    return (
        <AppShell title={article.description}>
            <PageHeader
                back={{ href: urls.index, label: 'Catalogo' }}
                eyebrow={`Codice ${article.code}`}
                title={article.description}
                description={article.description2 ?? undefined}
            />
            <Card>
                <CardHeader title="Scheda articolo" actions={<Availability article={article} />} />
                <CardBody>
                    <DescriptionList
                        items={[
                            { term: 'Codice', value: article.code },
                            ...optional('EAN', article.ean),
                            ...optional('Produttore', article.manufacturer),
                            ...optional('Modello', article.model),
                            ...optional('Famiglia', article.family),
                            ...optional('Gruppo merceologico', article.productGroup),
                            ...optional('Reparto', article.department),
                            ...optional('Categoria', article.category),
                            ...optional('Unità di misura', article.unit),
                            ...optional(
                                'Pezzi per cartone',
                                article.perCarton ? formatNumber(Number(article.perCarton)) : null,
                            ),
                        ]}
                    />
                </CardBody>
            </Card>
        </AppShell>
    );
}
