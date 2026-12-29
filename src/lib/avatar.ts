import { supabase } from '@/lib/supabase';
import { getAvatarStoragePath } from '@/lib/avatarRules.js';
import { getAvatarCacheKey, shouldResetAvatarUrlCache } from '@/lib/avatarCache.js';

export { getAvatarStoragePath };

export const AVATAR_MAX_BYTES = 2 * 1024 * 1024;
export const AVATAR_DIM = 512;
export const AVATAR_MAX_INPUT_BYTES = 20 * 1024 * 1024;
export const AVATAR_SIGNED_URL_TTL_SECONDS = 300;

const signedUrlCache = new Map<string, { url: string; expiresAt: number }>();
const signedUrlRequests = new Map<string, Promise<string | null>>();
let authCacheGeneration = 0;
let authUserId: string | null | undefined;

supabase.auth.onAuthStateChange((event, session) => {
  const nextUserId = session?.user?.id ?? null;
  if (authUserId !== undefined && shouldResetAvatarUrlCache(event, authUserId, nextUserId)) {
    authCacheGeneration += 1;
    signedUrlCache.clear();
    signedUrlRequests.clear();
  }
  authUserId = nextUserId;
});

function isHeic(file: File): boolean {
  const t = file.type.toLowerCase();
  if (t === 'image/heic' || t === 'image/heif') return true;
  const ext = file.name.split('.').pop()?.toLowerCase() ?? '';
  return ext === 'heic' || ext === 'heif';
}

async function convertHeic(file: File): Promise<Blob> {
  const heic2any = (await import('heic2any')).default;
  const result = await heic2any({ blob: file, toType: 'image/jpeg', quality: 0.9 });
  return Array.isArray(result) ? result[0] : result;
}

function loadImage(src: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.onload = () => {
      if (img.naturalWidth === 0 || img.naturalHeight === 0) {
        reject(new Error('Изображение пустое'));
        return;
      }
      resolve(img);
    };
    img.onerror = () => reject(new Error('Не удалось загрузить изображение'));
    img.src = src;
  });
}

async function fileToImage(file: Blob): Promise<HTMLImageElement> {
  const url = URL.createObjectURL(file);
  try {
    return await loadImage(url);
  } finally {
    URL.revokeObjectURL(url);
  }
}

async function imageToJpegBlob(img: HTMLImageElement, dim = AVATAR_DIM): Promise<Blob> {
  const canvas = document.createElement('canvas');
  canvas.width = dim;
  canvas.height = dim;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Не удалось обработать изображение');
  ctx.fillStyle = '#0b0b0f';
  ctx.fillRect(0, 0, dim, dim);
  const scale = Math.max(dim / img.naturalWidth, dim / img.naturalHeight);
  const sw = img.naturalWidth * scale;
  const sh = img.naturalHeight * scale;
  ctx.drawImage(img, (dim - sw) / 2, (dim - sh) / 2, sw, sh);
  const blob = await new Promise<Blob>((resolve, reject) => {
    canvas.toBlob(
      (b) => (b && b.size > 0 ? resolve(b) : reject(new Error('Не удалось обработать изображение'))),
      'image/jpeg',
      0.9,
    );
  });
  return blob;
}

/**
 * Resolves a database avatar reference to a short-lived URL.
 * Avatar references are paths, never public URLs. Cache entries are kept
 * shorter than the signed URL lifetime to limit the useful life of copied links.
 */
export async function resolveAvatarImageUrl(value: string | null | undefined): Promise<string | null> {
  if (!value) return null;
  const path = getAvatarStoragePath(value);
  if (!path) return null;

  const requestGeneration = authCacheGeneration;
  const cacheKey = getAvatarCacheKey(requestGeneration, value);
  const cached = signedUrlCache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now() + 30_000) return cached.url;

  const existing = signedUrlRequests.get(cacheKey);
  if (existing) return existing;

  const request = (async () => {
    try {
      const { data, error } = await supabase.storage
        .from('avatars')
        .createSignedUrl(path, AVATAR_SIGNED_URL_TTL_SECONDS);
      if (error || !data?.signedUrl || requestGeneration !== authCacheGeneration) return null;

      signedUrlCache.set(cacheKey, {
        url: data.signedUrl,
        expiresAt: Date.now() + (AVATAR_SIGNED_URL_TTL_SECONDS - 30) * 1000,
      });
      return data.signedUrl;
    } catch {
      return null;
    }
  })();

  signedUrlRequests.set(cacheKey, request);
  try {
    return await request;
  } finally {
    if (signedUrlRequests.get(cacheKey) === request) {
      signedUrlRequests.delete(cacheKey);
    }
  }
}

export function invalidateAvatarImageUrl(value: string | null | undefined): void {
  if (!value) return;
  const cacheKey = getAvatarCacheKey(authCacheGeneration, value);
  signedUrlCache.delete(cacheKey);
  signedUrlRequests.delete(cacheKey);
}

/**
 * Prepares the original image for the interactive crop editor.
 * Keep the original aspect ratio here; the editor performs the only crop.
 */
export async function prepareAvatarCropSource(file: File): Promise<Blob> {
  if (!file.type.startsWith('image/') && !isHeic(file)) {
    throw new Error('Можно загружать только изображения');
  }
  if (file.size > AVATAR_MAX_INPUT_BYTES) {
    throw new Error('Файл слишком большой. Выбери изображение до 20 МБ.');
  }

  if (!isHeic(file)) return file;

  try {
    return await convertHeic(file);
  } catch {
    throw new Error(
      'Не удалось обработать HEIC-фото. Попробуй сделать снимок прямо в приложении или сохрани фото как JPG.',
    );
  }
}

/**
 * Normalizes an image to a centered 512×512 JPEG.
 * Use prepareAvatarCropSource when the user needs to choose the crop interactively.
 */
export async function normalizeImageFile(
  file: File,
): Promise<{ blob: Blob; mime: string; ext: string }> {
  const source = await prepareAvatarCropSource(file);
  const img = await fileToImage(source);
  const blob = await imageToJpegBlob(img);
  return { blob, mime: 'image/jpeg', ext: 'jpg' };
}

/** Обрезает выбранный файл в квадрат 512×512 (cover-crop по центру). */
export async function cropToSquareBlob(file: File): Promise<Blob> {
  const { blob } = await normalizeImageFile(file);
  return blob;
}

/**
 * Uploads to the user's single allowed private avatar object.
 * The database stores a path reference plus a version marker, not a public URL.
 */
export async function uploadAvatarBlob(userId: string, blob: Blob, ext = 'jpg'): Promise<string> {
  if (ext !== 'jpg') throw new Error('Поддерживается только JPEG');
  if (blob.size > AVATAR_MAX_BYTES) {
    throw new Error('Размер файла не должен превышать 2 МБ');
  }

  const path = `${userId}/avatar.jpg`;
  const { error: upErr } = await supabase.storage
    .from('avatars')
    .upload(path, blob, { cacheControl: '0', upsert: true, contentType: 'image/jpeg' });
  if (upErr) throw upErr;

  const reference = `${path}?v=${Date.now()}`;
  invalidateAvatarImageUrl(reference);
  return reference;
}

/** Removes the user's avatar object using either its path or a legacy URL. */
export async function removeAvatarFromStorage(value: string): Promise<void> {
  const path = getAvatarStoragePath(value);
  if (!path) throw new Error('Недопустимый путь аватара');

  const { error } = await supabase.storage.from('avatars').remove([path]);
  if (error) throw error;
  invalidateAvatarImageUrl(value);
}
