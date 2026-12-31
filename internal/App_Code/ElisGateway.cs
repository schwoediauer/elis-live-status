using System;
using System.Configuration;
using System.Threading;
using System.ServiceModel;
using ELIS.ELISWCF;
using ELIS.ELISWCFClient;

namespace ElisInternal {
    // The installed vendor client is the supported ELIS login boundary (WCF manual, 09.03.2026).
    // No access to ELIS passwords, database, machine keys or existing browser cookies.
    public sealed class ElisGateway : IElisGateway {
        static readonly SemaphoreSlim slots=new SemaphoreSlim(4,4);
        readonly string group;
        readonly string port;
        public ElisGateway() {
            group=ConfigurationManager.AppSettings["MemberGroup"];
            port=ConfigurationManager.AppSettings["ElisLocalPort"];
            int n;
            if(group!="Mannschaft" || !Int32.TryParse(port,out n) || n<1||n>65535) throw new InvalidOperationException();
        }
        static MemberTicket ConvertTicket(WCFTicket t) {
            if(t==null)return null;
            return new MemberTicket { TicketId=t.TicketID, UserId=t.UserId, Active=t.TicketActiv };
        }
        T Call<T>(Func<ELISWCFServiceClient,T> op) {
            // Fixed loopback only; do not make netTcp or raw XML externally reachable.
            if(!slots.Wait(TimeSpan.FromSeconds(1)))throw new InvalidOperationException();
            try{
            var factory=new ELISWCFClientFunctions("127.0.0.1",port);
            bool secured=false; var client=factory.getWCFServiceClient(ref secured);
            if(client==null)throw new InvalidOperationException();
            try {
                client.InnerChannel.OperationTimeout=TimeSpan.FromSeconds(5);
                var result=op(client); ((ICommunicationObject)client).Close(TimeSpan.FromSeconds(2)); return result;
            } catch { client.Abort(); throw; }
            } finally {slots.Release();}
        }
        public MemberTicket Login(string user,string password) { return Call(c=>ConvertTicket(c.CreateTicket(user,password))); }
        public MemberTicket Check(Guid ticket) { return Call(c=>ConvertTicket(c.CheckTicket(ticket,ticket))); }
        public bool IsMember(int id) { return id>0 && Call(c=>c.BenutzerGruppenIsBenutzerMitglied(id,group)); }
        public void Close(Guid ticket) { Call(c=>c.CloseTicket(ticket,ticket)); }
    }
}
