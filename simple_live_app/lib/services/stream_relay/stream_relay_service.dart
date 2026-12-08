import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/services/stream_relay/flv_demuxer.dart';
import 'package:uuid/uuid.dart';

/// 本地「续流中转」服务。
///
/// 把带时效的直播直链包成一条本地 HTTP 流下发给播放器；在旧直链到期
/// （CDN 主动断开）之前，用同一条线路重新取流，并新流在 FLV tag 边界上
/// 接续到已转发的字节流里，对播放器表现为一条不中断的流。
///
/// 背景：斗鱼下发给第三方的 FLV 直链固定 300 秒寿命，到点 CDN 直接 EOF，
/// 与网络、线路、清晰度无关。未登录（游客模式）时取流接口只会下发这种
/// 短效直链，不处理的话播放约 5 分钟就会停在最后一帧。斗鱼官方网页端的
/// 做法就是每 ~300 秒重新调一次取流接口续签，这里做的是同一件事。
///
/// 续流来源由上层登记：中转只拿到 [StreamRenewContext]（房间 / 清晰度 / 线路
/// + 取流入口），到期时自己调取流接口重取直链，core 与播放器都不需要感知。
///
/// 接续之所以成立：斗鱼 flv tag 用推流会话的绝对时间戳，重新取流后时间轴
/// 延续而非归零，因此不需要改写时间戳，只要丢掉新流的文件头与初始化 tag，
/// 并从第一个未落后于已转发位置的数据接上即可（见 [FlvDemuxer]）。接续流与
/// 旧流是同一路编码，音频帧与视频 P 帧延续播放器已有的解码状态，无需等
/// 关键帧。
class StreamRelayService extends GetxService {
  static StreamRelayService get instance => Get.find<StreamRelayService>();

  /// 直播直链的寿命。斗鱼实测各线路误差 < 0.5s（部分线路 URL 甚至不带
  /// expire 参数但同样准时断开，是服务端策略）。测试里会调短。
  Duration streamTtl = const Duration(seconds: 300);

  /// 提前多久预取下一条流。实测取流 ~650ms + 首个关键帧 ~220ms，
  /// 留过长会让预取连接在切换前积压过多数据。
  Duration renewLead = const Duration(seconds: 5);

  /// 预取连接挂着不用的上限：超过仍未用上，说明这条直链寿命明显长于
  /// [streamTtl]，放弃预取，避免白白挂一条连接。
  Duration prefetchHold = const Duration(seconds: 30);

  /// 上游静默多久视为卡死，按「旧流结束」处理并尝试续流。
  Duration readTimeout = const Duration(seconds: 15);

  /// 建立上游连接的超时。
  Duration openTimeout = const Duration(seconds: 20);

  /// 旧流结束后，连续续流失败多少次放弃（配指数退避，覆盖约 15~20 秒的
  /// 取流接口瞬时不可用；仍失败再交回播放层重试）。
  int maxRenewFailures = 10;

  /// 续流失败后的重试间隔。
  Duration renewRetryDelay = const Duration(milliseconds: 500);

  /// 接续段时间轴对齐超时：超过这个时间仍没有任何 tag 能接上，视为时间轴
  /// 已重置（主播重开播等），放弃接续、关闭响应，交给播放层重试。
  Duration alignWaitTimeout = const Duration(seconds: 10);

  /// 给 CDN 的默认 UA。浏览器 UA 对防盗链最稳妥。
  static const String defaultUserAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

  HttpServer? _server;
  Future<HttpServer>? _serverFuture;
  int _serverGeneration = 0;
  int _port = 0;
  final Map<String, _RelaySession> _sessions = {};

  /// 中转地址前缀，用于判断一个播放地址是否由本服务下发。
  bool isRelayUrl(String url) => url.startsWith("http://127.0.0.1:$_port/s/");

  /// 登记一条直链的续流会话，返回应下发给播放器的本地地址。
  ///
  /// [renew] 为空时退化为纯转发（上游结束即结束），行为与直连一致。
  Future<String> register({
    required String url,
    StreamRenewContext? renew,
    Map<String, String>? headers,
  }) async {
    final generation = _serverGeneration;
    await _ensureServer();
    if (generation != _serverGeneration) {
      // 等待绑定期间服务被关闭/重建：本次登记作废，交给上层回退直链。
      throw StateError("续流中转服务已关闭");
    }
    final token = const Uuid().v4().replaceAll("-", "");
    _sessions[token] = _RelaySession(this, token, url, renew, headers);
    return "http://127.0.0.1:$_port/s/$token.flv";
  }

  /// 释放 [register] 返回的地址对应的会话：断开其上游连接，后续请求返回 404。
  void release(String localUrl) {
    final marker = "/s/";
    final start = localUrl.indexOf(marker);
    if (start < 0) {
      return;
    }
    var token = localUrl.substring(start + marker.length);
    if (token.endsWith(".flv")) {
      token = token.substring(0, token.length - 4);
    }
    _sessions.remove(token)?.dispose();
  }

  /// 关闭中转服务并释放全部会话（用于测试与重启）。
  Future<void> shutdown() async {
    for (final session in _sessions.values.toList()) {
      session.dispose();
    }
    _sessions.clear();
    _serverGeneration += 1; // 作废仍在途的绑定
    final server = _server;
    _server = null;
    _serverFuture = null;
    _port = 0;
    await server?.close(force: true);
  }

  /// 并发登记共享同一次绑定：两个同时到达的 [register] 不能各绑一个端口，
  /// 否则后者的地址会覆盖前者，前一个端口泄漏且不再满足 [isRelayUrl]。
  Future<HttpServer> _ensureServer() {
    final existing = _server;
    if (existing != null) {
      return Future.value(existing);
    }
    return _serverFuture ??= _bindServer(_serverGeneration);
  }

  Future<HttpServer> _bindServer(int generation) async {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (generation != _serverGeneration) {
        // 绑定期间服务已关闭（或已重建）：把新端口关掉，不要复活。
        await server.close(force: true);
        throw StateError("续流中转服务已关闭");
      }
      server.listen(
        _handleRequest,
        onError: (Object e) => Log.d("[relay] 中转服务异常: $e"),
      );
      _server = server;
      _port = server.port;
      Log.i("[relay] 续流中转服务已启动: http://127.0.0.1:$_port");
      return server;
    } catch (e) {
      if (generation == _serverGeneration) {
        _serverFuture = null; // 允许下次重试；已换代时不要动新 Future
      }
      rethrow;
    }
  }

  void _handleRequest(HttpRequest request) async {
    if (request.method != "GET") {
      // 只服务拉流；播放器（mpv/ffmpeg）只会发 GET，其他方法一律拒绝，
      // 避免为一次探测就白开一条上游连接。
      await _reject(request, HttpStatus.methodNotAllowed);
      return;
    }
    final segments = request.uri.pathSegments;
    if (segments.length != 2 || segments.first != "s") {
      await _reject(request, HttpStatus.notFound);
      return;
    }
    var token = segments[1];
    if (token.endsWith(".flv")) {
      token = token.substring(0, token.length - 4);
    }
    final session = _sessions[token];
    if (session == null || session.disposed) {
      await _reject(request, HttpStatus.notFound);
      return;
    }
    await session.serve(request);
  }

  Future<void> _reject(HttpRequest request, int status) async {
    try {
      request.response.statusCode = status;
      await request.response.close();
    } catch (_) {
      // 客户端可能已经断开，忽略。
    }
  }
}

/// 续流上下文：中转在旧流到期前据此重新取一条直链。
///
/// 上层只登记「重取需要什么」（房间、清晰度、线路）和取流入口，
/// 由中转自己在到期时调用。
class StreamRenewContext {
  StreamRenewContext({
    required this.roomId,
    required this.quality,
    required this.line,
    required Future<List<String>> Function() fetchUrls,
    this.host,
  }) : _fetchUrls = fetchUrls;

  /// 房间号（日志用）。
  final String roomId;

  /// 清晰度名（日志用）。
  final String quality;

  /// 线路下标，与注册时 `urls` 的顺序一致。
  final int line;

  /// 登记时这条线路的 CDN 主机名。
  ///
  /// 重取结果的线路顺序可能变（某条 CDN 本次取流失败会被跳过），
  /// 只按下标续流会悄悄换线；有主机名时优先按主机名找回同一条 CDN。
  final String? host;

  /// 重新取流的入口：返回该清晰度下的全部线路地址。
  final Future<List<String>> Function() _fetchUrls;

  /// 取回本线路的新直链。
  ///
  /// 优先按 [host] 找回同一条 CDN；没有主机名或主机名缺席时按线路下标
  /// 对应，线路数变少时退回第一条，至少保证拿到同清晰度的可用直链。
  Future<String> resolve() async {
    final urls = await _fetchUrls();
    if (urls.isEmpty) {
      throw StateError("续流失败：取流接口没有返回播放地址（房间 $roomId）");
    }
    final expectedHost = host;
    if (expectedHost != null && expectedHost.isNotEmpty) {
      for (final url in urls) {
        if (Uri.tryParse(url)?.host == expectedHost) {
          return url;
        }
      }
    }
    return urls[line < urls.length ? line : 0];
  }

  @override
  String toString() => "StreamRenewContext(room: $roomId, quality: $quality, line: $line)";
}

/// 一条直链的续流会话：保存重新取流所需的信息，派发并发的中转请求。
///
/// 会话本身不持有连接；每个 HTTP 请求对应一个独立的 [_RelayPipe]，
/// 与直连时播放器对同一 URL 建多条连接的行为一致。
class _RelaySession {
  _RelaySession(this.service, this.token, this.initialUrl, this.renew, this.headers);

  final StreamRelayService service;
  final String token;

  /// 取流接口刚下发的直链。首个请求优先使用它（省一次接口调用，
  /// 进入房间的等待不变），之后一律重新取流，避免拿到过期直链。
  final String initialUrl;

  /// 续流上下文；为空时退化为纯转发。
  final StreamRenewContext? renew;

  /// 转发给上游的请求头。
  final Map<String, String>? headers;

  final Set<_RelayPipe> _pipes = {};
  final DateTime createdAt = DateTime.now();
  bool _initialUrlAvailable = true;
  bool disposed = false;

  Future<void> serve(HttpRequest request) async {
    if (disposed) {
      try {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      } catch (_) {}
      return;
    }
    final pipe = _RelayPipe(this);
    _pipes.add(pipe);
    try {
      await pipe.run(request.response);
    } catch (e) {
      Log.d("[relay] 会话 $token 中转异常: $e");
      try {
        await request.response.close();
      } catch (_) {}
    } finally {
      _pipes.remove(pipe);
    }
  }

  /// 解析一条可用于连接的上游直链。
  Future<String> resolveUrl() async {
    if (_initialUrlAvailable) {
      _initialUrlAvailable = false;
      // 登记后很久才出现第一个请求（例如用户切到这条线路时直链已过期）：
      // 直接重取，别让播放器先撞一次失败。
      if (DateTime.now().difference(createdAt) < service.streamTtl) {
        return initialUrl;
      }
    }
    final renew = this.renew;
    if (renew == null) {
      return initialUrl;
    }
    return await renew.resolve();
  }

  void dispose() {
    disposed = true;
    for (final pipe in _pipes.toList()) {
      pipe.abort();
    }
    _pipes.clear();
  }
}

/// 一次中转请求（一个 HTTP 响应）的执行体。
class _RelayPipe {
  _RelayPipe(this.session);

  final _RelaySession session;

  final HttpClient _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  HttpResponse? _response;
  _Segment? _segment;
  final FlvTimeline _timeline = FlvTimeline();
  _Prefetch? _prefetch;

  /// 预取失败后的退避时间点，避免在解析循环里连续空转重试。
  DateTime? _prefetchRetryAt;

  /// 首段能否按 FLV 解析（不能就放弃维护时间轴，避免浪费）。
  bool _trackTimeline = true;

  bool _finished = false;

  bool get _renewable => session.renew != null;

  Future<void> run(HttpResponse response) async {
    _response = response;

    final _Upstream first;
    try {
      first = await _acquire();
    } catch (e) {
      Log.d("[relay] 打开上游失败: $e");
      try {
        response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
      // 复用统一的收尾：关闭响应与 HttpClient。
      await _finish();
      return;
    }

    response.statusCode = HttpStatus.ok;
    response.headers.contentType = ContentType("video", "x-flv");
    response.headers.set(HttpHeaders.cacheControlHeader, "no-store");
    _segment = _Segment(first, continuation: false);

    await _pump();
  }

  Future<void> _pump() async {
    while (!_finished) {
      _schedulePrefetch();

      List<int>? chunk;
      var ended = false;
      try {
        final segment = _segment!;
        final hasNext = await segment.reader.moveNext().timeout(session.service.readTimeout);
        if (hasNext) {
          chunk = segment.reader.current;
        } else {
          ended = true;
        }
      } catch (e) {
        if (!_finished) {
          Log.d("[relay] 上游读取结束/异常: $e");
        }
        ended = true;
      }
      if (_finished) {
        break;
      }

      if (ended) {
        final next = await _acquireNext();
        if (_finished) {
          // 等待期间会话被释放：新取到的上游没人消费，立刻放掉。
          if (next != null) {
            unawaited(next.close());
          }
          break;
        }
        if (next == null) {
          break;
        }
        // 旧连接已结束（或已判死），顺手放掉它的迭代器。
        final previous = _segment;
        if (previous != null) {
          unawaited(previous.upstream.close());
        }
        _segment = _Segment(next, continuation: true);
        continue;
      }

      if (_segment!.continuation) {
        if (!await _forwardContinuation(chunk!)) {
          break;
        }
      } else {
        if (!await _send(chunk!)) {
          break;
        }
        _trackFirstSegment(chunk);
      }
    }

    await _finish();
  }

  // ------------------------------------------------------------------ 预取与续流

  /// 旧流临近到期时提前取好下一条；挂太久没用上则放弃（直链寿命明显更长）。
  void _schedulePrefetch() {
    if (!_renewable) {
      return;
    }
    final segment = _segment!;
    if (segment.prefetchDisabled) {
      return;
    }
    final now = DateTime.now();
    final prefetch = _prefetch;
    if (prefetch != null) {
      if (prefetch.failed) {
        // 旧流还没结束：丢掉失败的预取，退避后继续尝试。
        // 取流接口偶尔会瞬时不可用，预取期内多试几次就能无缝接续。
        prefetch.abandon();
        _prefetch = null;
        _prefetchRetryAt = now.add(session.service.renewRetryDelay);
      } else if (now.difference(prefetch.createdAt) > session.service.prefetchHold) {
        prefetch.abandon();
        _prefetch = null;
        segment.prefetchDisabled = true;
        Log.d("[relay] 预取长时间未用上，本段起停止预取");
        return;
      } else {
        return;
      }
    }
    final retryAt = _prefetchRetryAt;
    if (retryAt != null && now.isBefore(retryAt)) {
      return;
    }
    if (now.difference(segment.acquiredAt) + session.service.renewLead >= session.service.streamTtl) {
      _prefetchRetryAt = null;
      _prefetch = _Prefetch(_acquire(buffered: true), createdAt: now);
    }
  }

  /// 旧流结束（EOF / 错误 / 静默超时）后取接续段：优先用预取，失败则同步补取。
  Future<_Upstream?> _acquireNext() async {
    if (!_renewable) {
      return null;
    }

    final prefetch = _prefetch;
    _prefetch = null;
    if (prefetch != null) {
      final upstream = await prefetch.take();
      if (upstream != null) {
        Log.d("[relay] 旧流结束，使用预取的新流接续");
        return upstream;
      }
    }

    // 指数退避、封顶 2 秒：取流接口偶尔会瞬时不可用（风控抖动、网关 502 等），
    // 过早放弃会硬断整条流，恢复代价（播放器 EOF 重连、切线路）远比多等几秒大。
    var delay = session.service.renewRetryDelay;
    for (var i = 0; i < session.service.maxRenewFailures; i++) {
      try {
        final upstream = await _acquire();
        Log.d("[relay] 已重新取流接续（第 ${i + 1} 次尝试）");
        return upstream;
      } catch (e) {
        Log.d("[relay] 续流失败 ${i + 1}/${session.service.maxRenewFailures}: $e");
        if (i < session.service.maxRenewFailures - 1) {
          await Future<void>.delayed(delay);
          final next = delay.inMilliseconds * 2;
          delay = Duration(milliseconds: next > 2000 ? 2000 : next);
        }
      }
      if (_finished) {
        return null;
      }
    }
    Log.d("[relay] 续流放弃，本次中转结束（由播放层重试）");
    return null;
  }

  /// 打开一条上游流。[buffered] 为 true 时（预取）立刻开始读进内存缓冲，
  /// 保证切换时数据边缘尽可能新鲜。
  Future<_Upstream> _acquire({bool buffered = false}) async {
    final url = await session.resolveUrl();
    final request = await _client.getUrl(Uri.parse(url)).timeout(session.service.openTimeout);
    request.headers.set(HttpHeaders.userAgentHeader, StreamRelayService.defaultUserAgent);
    session.headers?.forEach((key, value) {
      request.headers.set(key, value);
    });
    final response = await request.close().timeout(session.service.openTimeout);
    if (response.statusCode != HttpStatus.ok) {
      final status = response.statusCode;
      await response.drain<void>().catchError((Object _) {});
      throw HttpException("上游返回 $status", uri: Uri.parse(url));
    }
    final source = StreamIterator<List<int>>(response);
    return _Upstream(buffered ? _BufferedReader(source) : _SocketReader(source));
  }

  // ------------------------------------------------------------------ 数据转发

  /// 首段：原样转发上游字节块，写入粒度与上游一致（逐 tag 转发会把一次写
  /// 放大成几十次，反而拖累播放流畅度）。同时旁路解析，记录时间轴位置。
  void _trackFirstSegment(List<int> chunk) {
    if (!_renewable || !_trackTimeline) {
      return;
    }
    final demuxer = _segment!.demuxer;
    demuxer.push(chunk);
    // 文件头已随原始字节发出，这里仅消费掉。
    demuxer.takeHeader();
    while (true) {
      final tag = demuxer.nextTag(keepRaw: false);
      if (tag == null) {
        break;
      }
      _timeline.observe(tag);
    }
    if (demuxer.isDesynced) {
      // 不是可解析的 FLV，放弃维护时间轴，退化为纯转发。
      Log.d("[relay] 上游不是可解析的 FLV，停止时间轴跟踪");
      _trackTimeline = false;
      demuxer.reset();
    }
  }

  /// 接续段：丢弃文件头与初始化 tag，从第一个未落后于旧流位置的数据接上，
  /// 并丢掉 CDN 回吐的重复 GOP。
  ///
  /// 接续流与旧流是同一条直播（同清晰度、同 CDN），音频帧与视频 P 帧都
  /// 延续播放器已有的解码状态，因此**不必等关键帧**——等关键帧会让画面在
  /// 接缝处冻结一到两个 GOP。只有时间轴整体重置（主播重开播）时所有 tag
  /// 都“落后”，对齐超时后放弃本次接续，交回播放层重试。
  /// 返回 false 表示应当结束本次中转。
  Future<bool> _forwardContinuation(List<int> chunk) async {
    final segment = _segment!;
    final demuxer = segment.demuxer;
    demuxer.push(chunk);
    // 接续段的文件头必须丢弃，播放器只认首段那一个。
    demuxer.takeHeader();
    if (demuxer.isDesynced) {
      // 接续流不是可解析的 FLV（或字节流已错位）：别让缓冲无限增长，
      // 放弃本次接续，关闭响应交给播放层重试。
      Log.d("[relay] 接续流无法按 FLV 解析，放弃本次接续");
      return false;
    }

    final out = BytesBuilder(copy: false);
    while (true) {
      final tag = demuxer.nextTag();
      if (tag == null) {
        break;
      }
      // 接续段的元数据与初始化 tag 一律丢弃，播放器已经初始化过。
      if (tag.tagType == kFlvTagTypeScript || tag.isSequenceHeader) {
        continue;
      }
      if (!_timeline.isNotBehind(tag)) {
        // CDN 会回吐一个 GOP 的缓冲，重复部分直接丢弃。
        continue;
      }
      if (!segment.aligned) {
        segment.aligned = true;
        Log.d("[relay] 接续已对齐 ts=${tag.timestamp}");
      }
      _timeline.observe(tag);
      out.add(tag.raw);
    }

    if (!segment.aligned && DateTime.now().difference(segment.startedAt) > session.service.alignWaitTimeout) {
      // 一直对不上旧时间轴（主播重开播导致时间轴重置等）：
      // 放弃本次接续，关闭响应交给播放层的重试逻辑。
      Log.d("[relay] 接续段时间轴无法对齐，放弃");
      return false;
    }

    // 聚合后一次发出，保持与首段相近的写入粒度。
    if (out.length > 0 && !await _send(out.takeBytes())) {
      return false;
    }
    return true;
  }

  Future<bool> _send(List<int> bytes) async {
    final response = _response;
    if (response == null || _finished) {
      return false;
    }
    try {
      response.add(bytes);
      await response.flush();
      return true;
    } catch (e) {
      Log.d("[relay] 客户端已断开: $e");
      return false;
    }
  }

  // ------------------------------------------------------------------ 收尾

  /// 由会话在释放时调用：中断上游读取并关闭响应，播放器会看到流结束。
  void abort() {
    if (_finished) {
      return;
    }
    unawaited(_finish());
  }

  Future<void> _finish() async {
    if (_finished) {
      return;
    }
    _finished = true;
    _prefetch?.abandon();
    _prefetch = null;
    try {
      await _segment?.upstream.close();
    } catch (_) {}
    _client.close(force: true);
    try {
      await _response?.close();
    } catch (_) {}
  }
}

/// 一条上游流的读取状态。
class _Segment {
  _Segment(this.upstream, {required this.continuation})
      : demuxer = FlvDemuxer(),
        startedAt = DateTime.now(),
        aligned = !continuation;

  final _Upstream upstream;
  _UpstreamReader get reader => upstream.reader;
  final FlvDemuxer demuxer;

  /// 开始读取这条流的时刻（接续等关键帧的超时从这里起算）。
  final DateTime startedAt;

  /// 拿到这条直链的时刻。斗鱼直链的寿命从取流时刻起算：预取来的直链
  /// 可能比开始读取早数秒，预取排期必须按它，否则会低估已消耗的寿命。
  DateTime get acquiredAt => upstream.acquiredAt;

  /// 是否为接续段。首段原样转发上游字节块；接续段需要在 tag 边界上裁剪。
  final bool continuation;

  /// 接续段是否已对齐到旧时间轴（遇到第一个可转发 tag 后置位）。
  bool aligned;

  /// 预取长时间用不上后置位：本段不再尝试预取。
  bool prefetchDisabled = false;
}

class _Upstream {
  _Upstream(this.reader) : acquiredAt = DateTime.now();

  final _UpstreamReader reader;

  /// 拿到这条直链的时刻（直链寿命起点）。
  final DateTime acquiredAt;
  bool _closed = false;

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await reader.cancel();
  }
}

/// 读取一条上游流的抽象：可以直读 socket，也可以先持续读进内存缓冲（预取）。
abstract class _UpstreamReader {
  Future<bool> moveNext();
  List<int> get current;
  Future<void> cancel();
}

/// 直读 socket。
class _SocketReader implements _UpstreamReader {
  _SocketReader(this._inner);

  final StreamIterator<List<int>> _inner;

  @override
  Future<bool> moveNext() => _inner.moveNext();

  @override
  List<int> get current => _inner.current;

  @override
  Future<void> cancel() => _inner.cancel();
}

/// 预取连接的缓冲读取器：连接一建立就持续把数据读进内存（有上限）。
///
/// 不读的话，数据会积压在系统 socket 缓冲区里：接收窗口塞满后 CDN 会
/// 暂停发流，数据边缘停在数秒之前，续流切换时新旧两路之间就会出现可见的
/// 画面空档。持续预读让数据边缘始终贴着直播最新处，接缝只剩网络时延差。
class _BufferedReader implements _UpstreamReader {
  _BufferedReader(this._source) {
    unawaited(_fill());
  }

  final StreamIterator<List<int>> _source;
  final ListQueue<List<int>> _queue = ListQueue();
  int _queuedBytes = 0;
  List<int> _current = const [];
  bool _ended = false;
  bool _cancelled = false;
  Completer<void>? _consumerWakeup;
  Completer<void>? _producerWakeup;

  /// 内存缓冲上限：超过就先停读，等消费方取走再继续（连接保持存活）。
  static const int maxBufferedBytes = 16 << 20;

  Future<void> _fill() async {
    try {
      while (!_cancelled) {
        if (_queuedBytes > maxBufferedBytes) {
          final wake = _producerWakeup = Completer<void>();
          await wake.future;
          continue;
        }
        final hasNext = await _source.moveNext();
        if (!hasNext) {
          break;
        }
        final chunk = _source.current;
        _queue.add(chunk);
        _queuedBytes += chunk.length;
        final wake = _consumerWakeup;
        _consumerWakeup = null;
        wake?.complete();
      }
    } catch (_) {
      // 连接中断按流结束处理。
    }
    _ended = true;
    final wake = _consumerWakeup;
    _consumerWakeup = null;
    wake?.complete();
  }

  @override
  Future<bool> moveNext() async {
    while (_queue.isEmpty) {
      if (_ended || _cancelled) {
        return false;
      }
      final wake = _consumerWakeup = Completer<void>();
      await wake.future;
    }
    _current = _queue.removeFirst();
    _queuedBytes -= _current.length;
    final wake = _producerWakeup;
    _producerWakeup = null;
    wake?.complete();
    return true;
  }

  @override
  List<int> get current => _current;

  @override
  Future<void> cancel() async {
    _cancelled = true;
    final consumer = _consumerWakeup;
    _consumerWakeup = null;
    consumer?.complete();
    final producer = _producerWakeup;
    _producerWakeup = null;
    producer?.complete();
    await _source.cancel();
  }
}

/// 一次「提前取好的下一条流」。连接已建立（响应头已到），但先不读响应体：
/// 等旧流结束再消费，避免预取的数据大量堆在内存里。
class _Prefetch {
  _Prefetch(Future<_Upstream> future, {required this.createdAt}) {
    future.then(
      (upstream) {
        if (_abandoned) {
          unawaited(upstream.close());
        } else {
          _upstream = upstream;
        }
        _done.complete();
      },
      onError: (Object e) {
        _error = e;
        _done.complete();
      },
    );
  }

  final DateTime createdAt;
  final Completer<void> _done = Completer<void>();
  _Upstream? _upstream;
  Object? _error;
  bool _abandoned = false;

  /// 放弃：已就绪则立刻断开，未就绪则等它返回后断开。
  void abandon() {
    _abandoned = true;
    final upstream = _upstream;
    _upstream = null;
    if (upstream != null) {
      unawaited(upstream.close());
    }
  }

  /// 是否已失败完成（连接/取流失败）。
  bool get failed => _done.isCompleted && _error != null;

  /// 取结果；已被放弃或失败时返回 null。
  Future<_Upstream?> take() async {
    await _done.future;
    if (_abandoned) {
      return null;
    }
    final error = _error;
    if (error != null) {
      Log.d("[relay] 预取失败: $error");
      return null;
    }
    final upstream = _upstream;
    _upstream = null;
    return upstream;
  }
}
