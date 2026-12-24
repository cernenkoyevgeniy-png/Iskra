import { useEffect, useState } from 'react';
import { ImageOff } from 'lucide-react';
import { resolveMatchMediaUrl } from '@/lib/matches';

type Props = {
  path: string | null | undefined;
  alt?: string;
  className?: string;
  imageClassName?: string;
};

export default function MatchMediaImage({
  path,
  alt = '',
  className = '',
  imageClassName = 'h-full w-full object-cover',
}: Props) {
  const [url, setUrl] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let active = true;
    setUrl(null);
    setFailed(false);
    if (!path) return () => { active = false; };

    void resolveMatchMediaUrl(path).then((value) => {
      if (active) {
        if (value) setUrl(value);
        else setFailed(true);
      }
    }).catch(() => {
      if (active) setFailed(true);
    });

    return () => { active = false; };
  }, [path]);

  if (!path || failed) return null;
  if (!url) {
    return <div className={'animate-pulse bg-white/[0.04] ' + className} aria-label="Загрузка фото" />;
  }

  return (
    <div className={'overflow-hidden ' + className}>
      <img
        src={url}
        alt={alt}
        loading="lazy"
        referrerPolicy="no-referrer"
        className={imageClassName}
        onError={() => setFailed(true)}
      />
    </div>
  );
}
