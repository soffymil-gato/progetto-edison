<?php

declare(strict_types=1);

namespace App\Domain\Catalog;

/**
 * Article of the company catalogue as shown to customers. No prices, VAT or
 * supplier data: they are never read from the company database.
 */
final readonly class CatalogArticle
{
    public function __construct(
        public int $id,
        public string $code,
        public string $description,
        public ?string $description2,
        public ?string $ean,
        public ?string $model,
        public ?string $manufacturer,
        public ?string $department,
        public ?string $category,
        public ?string $family,
        public ?string $productGroup,
        public ?string $unit,
        public ?string $perCarton,
        public bool $cancelled,
        /** Available quantity (stock minus reserved), as a decimal string; null = no stock rows. */
        public ?string $available,
    ) {}

    public static function fromRow(object $row): self
    {
        $data = (array) $row;

        return new self(
            id: (int) $data['IDArticolo'],
            code: trim((string) $data['CodiceArt']),
            description: trim((string) $data['Descrizione']),
            description2: self::text($data['Descrizione2'] ?? null),
            ean: self::text($data['EAN'] ?? null),
            model: self::text($data['Modello'] ?? null),
            manufacturer: self::text($data['PRODUTTORE'] ?? null),
            department: self::text($data['REPARTO'] ?? null),
            category: self::text($data['categoria'] ?? null),
            family: self::text($data['Famiglia'] ?? null),
            productGroup: self::text($data['GruppoMerc'] ?? null),
            unit: self::text($data['UNMIS'] ?? null),
            perCarton: self::quantity($data['QtaxCartone'] ?? null),
            cancelled: (bool) ($data['Annullato'] ?? false),
            available: self::quantity($data['disponibile'] ?? null),
        );
    }

    public function isAvailable(): bool
    {
        return $this->available !== null && (float) $this->available > 0;
    }

    /** @return array<string, mixed> */
    public function toArray(): array
    {
        return [
            'id' => $this->id,
            'code' => $this->code,
            'description' => $this->description,
            'description2' => $this->description2,
            'ean' => $this->ean,
            'model' => $this->model,
            'manufacturer' => $this->manufacturer,
            'department' => $this->department,
            'category' => $this->category,
            'family' => $this->family,
            'productGroup' => $this->productGroup,
            'unit' => $this->unit,
            'perCarton' => $this->perCarton,
            'cancelled' => $this->cancelled,
            'available' => $this->isAvailable() ? $this->available : null,
            'isAvailable' => $this->isAvailable(),
        ];
    }

    private static function text(mixed $value): ?string
    {
        $text = is_scalar($value) ? trim((string) $value) : '';

        return $text === '' ? null : $text;
    }

    /** Decimal value without trailing zeros (e.g. "12.500" → "12.5"), as a string to keep precision. */
    private static function quantity(mixed $value): ?string
    {
        if ($value === null || ! is_numeric($value)) {
            return null;
        }

        $text = (string) $value;
        if (str_contains($text, '.')) {
            $text = rtrim(rtrim($text, '0'), '.');
        }

        return $text === '' || $text === '-0' ? '0' : $text;
    }
}
