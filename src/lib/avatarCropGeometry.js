export const AVATAR_CROP_STAGE = 224;

export function getAvatarCropGeometry(
  imageWidth,
  imageHeight,
  zoom = 1,
  offset = { x: 0, y: 0 },
  stageSize = AVATAR_CROP_STAGE,
  outputSize = 512,
) {
  const values = [imageWidth, imageHeight, zoom, offset?.x, offset?.y, stageSize, outputSize];
  if (!values.every(Number.isFinite)
    || imageWidth <= 0
    || imageHeight <= 0
    || zoom <= 0
    || stageSize <= 0
    || outputSize <= 0) {
    throw new RangeError('Invalid avatar crop geometry');
  }

  const baseScale = Math.max(stageSize / imageWidth, stageSize / imageHeight);
  const displayWidth = imageWidth * baseScale * zoom;
  const displayHeight = imageHeight * baseScale * zoom;
  const outputScale = outputSize / stageSize;
  const outputWidth = displayWidth * outputScale;
  const outputHeight = displayHeight * outputScale;

  return {
    displayWidth,
    displayHeight,
    outputX: (outputSize - outputWidth) / 2 + offset.x * outputScale,
    outputY: (outputSize - outputHeight) / 2 + offset.y * outputScale,
    outputWidth,
    outputHeight,
  };
}
