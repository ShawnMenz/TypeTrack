import Foundation

/// Intercept every URL before it can reach the network, including on a misconfigured host.
final class StreamFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        if url.path == "/v1/models" {
            let status = request.value(forHTTPHeaderField:"Authorization") == "Bearer fixture-denied" ? 403 : 200
            let result = HTTPURLResponse(url:url, statusCode:status,httpVersion:nil,headerFields:["Content-Type":"application/json"])!
            client?.urlProtocol(self,didReceive:result,cacheStoragePolicy:.notAllowed)
            let cursor = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first?.value
            let first = #"{"data":[{"id":"gpt-5.4-mini","created":5},{"id":"gpt-image-1"},{"id":"retired","shutdown_date":"2020-01-01"}],"has_more":true,"last_id":"ft:gpt-4o-mini:abc&+test"}"#
            let next = #"{"data":[{"id":"gpt-5.4-mini"},{"id":"gpt-5.4-mini-2026-03-17"},{"id":"o4-mini","created":2},{"id":"text-embedding-3-large"},{"id":"gpt-realtime"},{"id":"ft:gpt-4o-mini:abc&+test"}]}"#
            let data = cursor == nil ? first : cursor == "ft:gpt-4o-mini:abc&+test" ? next : "{}"
            client?.urlProtocol(self,didLoad:Data(data.utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type":"text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let data = """
        event: response.created
        data: {"type":"response.created"}

        event: response.output_text.delta
        data: {"type":"response.output_text.delta","delta":"你"}

        data: {"type":"response.output_text.delta","delta":"好！"}

        data: {"type":"response.output_text.done"}

        """ + "\n"
        // Split through UTF-8 scalars and JSON tokens on purpose.
        for byte in data.utf8 { client?.urlProtocol(self, didLoad: Data([byte])) }
        if request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-complete" {
            client?.urlProtocol(self, didLoad: Data("data: {\"type\":\"response.completed\"}\n\n".utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    static var configuration: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StreamFixture.self]
        return config
    }
}
