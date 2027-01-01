import { safeErrorMessage } from '@/lib/safeErrorMessage';
import { useDialogFocus } from '@/lib/dialogFocus';
import { useRef, useState, useEffect } from 'react';
import { prepareAvatarCropSource, AVATAR_DIM, uploadAvatarBlob } from '@/lib/avatar';
import { AVATAR_CROP_STAGE, getAvatarCropGeometry } from '@/lib/avatarCropGeometry.js';
import { Loader2, Camera, Trash2, Check, X, ZoomIn, ZoomOut, RotateCw } from 'lucide-react';

type Props = {
  userId: string;
  currentUrl: string | null;
  onSaved: (url: string) => void | Promise<void>;
  onRemoved: () => void | Promise<void>;
};

export default function AvatarEditor({ userId, currentUrl, onSaved, onRemoved }: Props) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  return (
    <>
      <div className="flex flex-wrap items-center gap-2">
        <button
          onClick={() => setOpen(true)}
          className="inline-flex items-center gap-1.5 rounded-full border border-white/15 px-3.5 py-1.5 text-xs font-semibold text-white/85 transition-colors hover:bg-white/5"
        >
          <Camera className="h-3.5 w-3.5" /> Изменить фото
        </button>
        {currentUrl && (
          <button
            onClick={async () => {
              setBusy(true);
              setErr(null);
              try {
                const { removeAvatar } = await import('@/lib/profiles');
                const storageFileRemoved = await removeAvatar(userId, currentUrl);
                await onRemoved();
                if (!storageFileRemoved) {
                  setErr('Фото убрано из профиля, но временный файл не удалось удалить из хранилища.');
                }
              } catch (e) {
                setErr(safeErrorMessage(e, 'Не удалось удалить фото.'));
              } finally {
                setBusy(false);
              }
            }}
            disabled={busy}
            className="inline-flex items-center gap-1.5 rounded-full border border-white/15 px-3.5 py-1.5 text-xs font-semibold text-white/70 transition-colors hover:bg-white/5 hover:text-rose-300 disabled:opacity-60"
          >
            {busy ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Trash2 className="h-3.5 w-3.5" />}
            Удалить фото
          </button>
        )}
        {err && <p className="text-xs text-rose-300">{err}</p>}
      </div>
      {open && (
        <CropModal
          userId={userId}
          onClose={() => setOpen(false)}
          onSaved={async (url) => {
            await onSaved(url);
            setOpen(false);
          }}
        />
      )}
    </>
  );
}

function CropModal({
  userId, onClose, onSaved,
}: { userId: string; onClose: () => void; onSaved: (url: string) => void | Promise<void> }) {
  const dialogRef = useDialogFocus<HTMLDivElement>(onClose);
  const inputRef = useRef<HTMLInputElement>(null);
  const [imgUrl, setImgUrl] = useState<string | null>(null);
  const [imageSize, setImageSize] = useState<{ width: number; height: number } | null>(null);
  const [zoom, setZoom] = useState(1);
  const [offset, setOffset] = useState({ x: 0, y: 0 });
  const [dragging, setDragging] = useState(false);
  const [dragStart, setDragStart] = useState({ x: 0, y: 0 });
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  const pickFile = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const f = e.target.files?.[0];
    if (!f) return;
    setErr(null);
    setImageSize(null);
    try {
      const source = await prepareAvatarCropSource(f);
      const u = URL.createObjectURL(source);
      setImgUrl(u);
      setZoom(1);
      setOffset({ x: 0, y: 0 });
    } catch (e2) {
      setErr(safeErrorMessage(e2, 'Не удалось открыть изображение.'));
    } finally {
      if (inputRef.current) inputRef.current.value = '';
    }
  };

  useEffect(() => {
    return () => {
      if (imgUrl) URL.revokeObjectURL(imgUrl);
    };
  }, [imgUrl]);

  const cropGeometry = imageSize
    ? getAvatarCropGeometry(imageSize.width, imageSize.height, zoom, offset)
    : null;

  const save = async () => {
    if (!imgUrl || !imageSize) return;
    setBusy(true);
    setErr(null);
    try {
      const blob = await renderCroppedBlob(imgUrl, zoom, offset);
      const url = await uploadAvatarBlob(userId, blob, 'jpg');
      await onSaved(url);
    } catch (e) {
      setErr(safeErrorMessage(e, 'Не удалось сохранить фото.'));
    } finally {
      setBusy(false);
    }
  };

  const onPointerDown = (e: React.PointerEvent) => {
    setDragging(true);
    setDragStart({ x: e.clientX - offset.x, y: e.clientY - offset.y });
    (e.target as HTMLElement).setPointerCapture(e.pointerId);
  };
  const onPointerMove = (e: React.PointerEvent) => {
    if (!dragging) return;
    setOffset({ x: e.clientX - dragStart.x, y: e.clientY - dragStart.y });
  };
  const onPointerUp = () => setDragging(false);

  return (
    <div className="fixed inset-0 z-[80] flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm" onClick={onClose}>
      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby="iskra-avatar-editor-title"
        aria-describedby="iskra-avatar-editor-description"
        tabIndex={-1}
        className="iskra-modal-card w-full max-w-md rounded-3xl border border-white/10 bg-ink-900 p-6 shadow-2xl"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between">
          <h2 id="iskra-avatar-editor-title" className="font-display text-lg font-bold">Аватар</h2>
          <button type="button" onClick={onClose} aria-label="Закрыть редактор аватара" className="rounded-full p-1.5 text-white/55 hover:bg-white/10 hover:text-white">
            <X className="h-5 w-5" />
          </button>
        </div>

        {/* Stage */}
        <div className="mt-4 flex flex-col items-center">
          <div
            className="relative h-56 w-56 touch-none select-none overflow-hidden rounded-full border border-white/15 bg-ink-800"
            onPointerDown={onPointerDown}
            onPointerMove={onPointerMove}
            onPointerUp={onPointerUp}
            onPointerLeave={onPointerUp}
          >
            {imgUrl ? (
              <img
                src={imgUrl}
                alt=""
                draggable={false}
                className="absolute left-1/2 top-1/2 max-h-none max-w-none select-none"
                onLoad={(event) => {
                  setImageSize({
                    width: event.currentTarget.naturalWidth,
                    height: event.currentTarget.naturalHeight,
                  });
                }}
                style={{
                  width: cropGeometry ? `${cropGeometry.displayWidth}px` : undefined,
                  height: cropGeometry ? `${cropGeometry.displayHeight}px` : undefined,
                  visibility: cropGeometry ? 'visible' : 'hidden',
                  transform: `translate(-50%, -50%) translate(${offset.x}px, ${offset.y}px)`,
                }}
              />
            ) : (
              <div className="flex h-full w-full flex-col items-center justify-center gap-3 text-white/40">
                <Camera className="h-8 w-8" />
                <p className="text-xs">Выбери фото из галереи</p>
              </div>
            )}
          </div>

          {imgUrl && (
            <div className="mt-4 flex items-center gap-3">
              <button
                onClick={() => setZoom((z) => Math.max(0.5, +(z - 0.1).toFixed(2)))}
                className="flex h-9 w-9 items-center justify-center rounded-full border border-white/15 text-white/80 hover:bg-white/5"
                title="Уменьшить"
                aria-label="Уменьшить фото"
              >
                <ZoomOut className="h-4 w-4" />
              </button>
              <input
                type="range"
                min={0.5}
                max={3}
                step={0.05}
                value={zoom}
                onChange={(e) => setZoom(parseFloat(e.target.value))}
                aria-label="Масштаб кадрирования"
                className="w-32 accent-spark-500"
              />
              <button
                onClick={() => setZoom((z) => Math.min(3, +(z + 0.1).toFixed(2)))}
                className="flex h-9 w-9 items-center justify-center rounded-full border border-white/15 text-white/80 hover:bg-white/5"
                title="Увеличить"
                aria-label="Увеличить фото"
              >
                <ZoomIn className="h-4 w-4" />
              </button>
              <button
                onClick={() => {
                  setZoom(1);
                  setOffset({ x: 0, y: 0 });
                }}
                className="flex h-9 w-9 items-center justify-center rounded-full border border-white/15 text-white/80 hover:bg-white/5"
                title="Сбросить"
                aria-label="Сбросить кадрирование"
              >
                <RotateCw className="h-4 w-4" />
              </button>
            </div>
          )}

          <input
            ref={inputRef}
            type="file"
            accept="image/jpeg,image/png,image/webp,image/heic,image/heif,image/*"
            onChange={pickFile}
            className="hidden"
          />
          <button
            onClick={() => inputRef.current?.click()}
            className="mt-4 inline-flex items-center gap-2 rounded-full border border-white/15 px-5 py-2.5 text-sm font-semibold text-white/85 hover:bg-white/5"
          >
            <Camera className="h-4 w-4" /> Выбрать фото
          </button>
          <p id="iskra-avatar-editor-description" className="mt-2 text-[11px] text-white/40">
            Перетаскивай для выбора области, меняй масштаб. JPG, PNG, WebP, HEIC. До 20 МБ.
          </p>
          {err && <p role="alert" className="mt-2 text-xs text-rose-300">{err}</p>}
        </div>

        <div className="mt-5 flex gap-2">
          <button onClick={onClose} className="flex-1 rounded-full border border-white/15 py-2.5 text-sm text-white/70">
            Отмена
          </button>
          <button
            onClick={save}
            disabled={!imgUrl || !imageSize || busy}
            className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-full bg-gradient-to-r from-spark-500 to-spark-600 py-2.5 text-sm font-semibold text-white disabled:opacity-50"
          >
            {busy ? <Loader2 className="h-4 w-4 animate-spin" /> : <Check className="h-4 w-4" />} Сохранить
          </button>
        </div>
      </div>
    </div>
  );
}

async function renderCroppedBlob(
  imgUrl: string,
  zoom: number,
  offset: { x: number; y: number },
): Promise<Blob> {
  const img = await new Promise<HTMLImageElement>((resolve, reject) => {
    const im = new Image();
    im.onload = () => {
      if (im.naturalWidth === 0 || im.naturalHeight === 0) {
        reject(new Error('Не удалось загрузить изображение'));
        return;
      }
      resolve(im);
    };
    im.onerror = () => reject(new Error('Не удалось загрузить изображение'));
    im.src = imgUrl;
  });

  const crop = getAvatarCropGeometry(
    img.naturalWidth,
    img.naturalHeight,
    zoom,
    offset,
    AVATAR_CROP_STAGE,
    AVATAR_DIM,
  );
  const canvas = document.createElement('canvas');
  canvas.width = AVATAR_DIM;
  canvas.height = AVATAR_DIM;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Не удалось обработать изображение');

  ctx.fillStyle = '#0b0b0f';
  ctx.fillRect(0, 0, AVATAR_DIM, AVATAR_DIM);
  ctx.drawImage(img, crop.outputX, crop.outputY, crop.outputWidth, crop.outputHeight);

  return new Promise<Blob>((resolve, reject) => {
    canvas.toBlob(
      (blob) => (blob && blob.size > 0 ? resolve(blob) : reject(new Error('Не удалось обработать изображение'))),
      'image/jpeg',
      0.9,
    );
  });
}
