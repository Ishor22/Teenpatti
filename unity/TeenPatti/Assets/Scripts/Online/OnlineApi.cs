using System;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Threading.Tasks;
using Newtonsoft.Json.Linq;

namespace TeenPatti.Online
{
    public sealed class GuestSession
    {
        public string UserId;
        public string Token;
        public long StartingPoints;
    }

    /// <summary>REST calls to the Teen Patti backend. Points are only read here; the server owns every change.</summary>
    public sealed class OnlineApi : IDisposable
    {
        private readonly HttpClient _http;
        public Uri BaseUrl { get; }

        public OnlineApi(Uri baseUrl, HttpMessageHandler handler = null)
        {
            BaseUrl = baseUrl ?? throw new ArgumentNullException(nameof(baseUrl));
            _http = handler != null ? new HttpClient(handler) : new HttpClient();
            _http.Timeout = TimeSpan.FromSeconds(15);
        }

        public async Task<GuestSession> CreateGuestAsync()
        {
            using var response = await _http.PostAsync(new Uri(BaseUrl, "/api/guest"), new StringContent("{}", Encoding.UTF8, "application/json"));
            var body = JObject.Parse(await response.Content.ReadAsStringAsync());
            if (!response.IsSuccessStatusCode) throw new OnlineException("Could not create a guest account: " + body["error"]);
            return new GuestSession
            {
                UserId = (string)body["userId"],
                Token = (string)body["token"],
                StartingPoints = (long)body["startingPoints"],
            };
        }

        /// <summary>Main account balance. Online play uses this value only.</summary>
        public async Task<long> GetBalanceAsync(string token)
        {
            var body = await GetAsync("/api/me", token);
            return (long)body["balance"];
        }

        public async Task<JObject> GetAsync(string path, string token)
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, new Uri(BaseUrl, path));
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
            using var response = await _http.SendAsync(request);
            var body = JObject.Parse(await response.Content.ReadAsStringAsync());
            if (!response.IsSuccessStatusCode) throw new OnlineException($"{path} failed: {body["error"]}");
            return body;
        }

        public void Dispose() => _http.Dispose();
    }

    public sealed class OnlineException : Exception
    {
        public OnlineException(string message) : base(message) { }
    }
}
