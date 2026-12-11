export type Article = {
    id: number;
    code: string;
    description: string;
    description2: string | null;
    ean: string | null;
    model: string | null;
    manufacturer: string | null;
    department: string | null;
    category: string | null;
    family: string | null;
    productGroup: string | null;
    unit: string | null;
    perCarton: string | null;
    cancelled: boolean;
    available: string | null;
    isAvailable: boolean;
};
