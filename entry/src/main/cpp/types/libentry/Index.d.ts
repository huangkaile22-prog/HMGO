export const submit: (query: string) => void;
export const poll: () => string;

export const scan: (rgba: ArrayBuffer, width: number, height: number, size: number, model: ArrayBuffer) => Promise<string>;
