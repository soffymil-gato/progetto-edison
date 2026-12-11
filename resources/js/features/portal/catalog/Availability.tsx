import { Badge } from '@/design-system/Badge';
import { formatNumber } from '@/lib/format';

import type { Article } from './types';

/** Availability of an article: colour is always paired with a text label. */
export function Availability({ article }: { article: Article }) {
    if (article.cancelled) {
        return (
            <Badge tone="neutral" dot>
                Annullato
            </Badge>
        );
    }
    if (!article.isAvailable || article.available === null) {
        return (
            <Badge tone="warning" dot>
                Non disponibile
            </Badge>
        );
    }
    return (
        <Badge tone="success" dot>
            Disponibile: {formatNumber(Number(article.available))}
            {article.unit ? ` ${article.unit}` : ''}
        </Badge>
    );
}
