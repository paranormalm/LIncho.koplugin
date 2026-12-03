-- Optional (setting "shrink_pages"): big WebP manga pages become screen-sized JPGs while downloading.
-- KOReader can shrink a JPG while opening it but must decode a WebP at full size, so a big WebP
-- page turns slowly on a Kindle. BLOCKING: runs inside the download subprocess.
-- Any problem (animated page, odd file, no memory) keeps the original page.
local Shrink = {}

Shrink.MAX_WIDTH = 1448 -- Paperwhite 10 long side: sharp even in landscape
Shrink.MIN_PIXELS = 2000000 -- smaller WebP pages (e.g. 900x1300) already open fast
Shrink.QUALITY = 85

local function webpSize(data)
    -- VP8X (extended) header keeps the canvas size at bytes 25..30 (minus one)
    if data:sub(13, 16) == "VP8X" then
        local a, b, c, d, e, f = data:byte(25, 30)
        if not f then return end
        return 1 + a + b * 256 + c * 65536, 1 + d + e * 256 + f * 65536
    elseif data:sub(13, 16) == "VP8 " then
        local a, b, c, d = data:byte(27, 30)
        if not d then return end
        return (a + b * 256) % 16384, (c + d * 256) % 16384
    elseif data:sub(13, 16) == "VP8L" then
        local a, b, c, d = data:byte(22, 25)
        if not d then return end
        local bits = a + b * 256 + c * 65536 + d * 16777216
        return bits % 16384 + 1, math.floor(bits / 16384) % 16384 + 1
    end
end

-- New size for a w x h page, or nil if it is small enough to keep.
function Shrink.target(w, h)
    -- a narrow tall strip is kept: as JPG at the same size it opens no faster
    if not (w and h) or w * h < Shrink.MIN_PIXELS or w <= Shrink.MAX_WIDTH then return end
    return Shrink.MAX_WIDTH, math.max(1, math.floor(h * Shrink.MAX_WIDTH / w + 0.5))
end

-- Returns the JPG bytes for a big WebP page, or nil to keep `data` as it is.
-- tmp: a scratch file path (removed after use).
function Shrink.page(data, ext, tmp)
    if ext ~= "webp" then return end
    local tw, th = Shrink.target(webpSize(data))
    if not tw then return end
    local ok, out = pcall(function()
        local WebP = require("ffi/webp")
        local webp = WebP.fromData(data, #data)
        local result
        local done, err = pcall(function()
            if webp.nb_frames ~= 1 then return end -- animated: keep it
            local bb = webp:getFrameImage(1, true) -- libwebp's own buffer, freed by close()
            local scaled = bb
            if bb:getWidth() ~= tw or bb:getHeight() ~= th then
                scaled = require("ffi/mupdf").scaleBlitBuffer(bb, tw, th)
            end
            local wrote = false
            if scaled:getType() == require("ffi/blitbuffer").TYPE_BBRGB32 then
                wrote = require("ffi/jpeg").encodeToFile(tmp, require("ffi").cast("unsigned char *", scaled.data), scaled:getWidth(),
                    scaled:getHeight(), 4, Shrink.QUALITY, scaled.stride)
            end
            if scaled ~= bb then scaled:free() end
            if not wrote then return end
            local f = io.open(tmp, "rb")
            if f then result = f:read("*a"); f:close() end
        end)
        webp:close()
        os.remove(tmp)
        if not done then error(err) end
        return result
    end)
    if ok and out and #out > 0 and out:sub(1, 2) == "\255\216" then return out end
end

return Shrink
