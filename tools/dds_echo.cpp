/* SPDX-License-Identifier: Apache-2.0 */
// dds_echo: prints every sample on one ROS 2 topic, read straight from DDS
// with QNX's own Fast-DDS. It checks that data reaches the ROS 2 wire (the
// "rt/" topic name and the ROS 2 type name) when no ROS 2 install is at hand.
// It is a test tool, not a stand-in for `ros2 topic echo`.
//
//   dds_echo <topic> string|float32 [count] [domain]
//   dds_echo chatter string 5        prints 5 samples of /chatter, then exits

#include <fastcdr/Cdr.h>
#include <fastcdr/FastBuffer.h>
#include <fastdds/dds/domain/DomainParticipant.hpp>
#include <fastdds/dds/domain/DomainParticipantFactory.hpp>
#include <fastdds/dds/subscriber/DataReader.hpp>
#include <fastdds/dds/subscriber/DataReaderListener.hpp>
#include <fastdds/dds/subscriber/SampleInfo.hpp>
#include <fastdds/dds/subscriber/Subscriber.hpp>
#include <fastdds/dds/subscriber/qos/DataReaderQos.hpp>
#include <fastdds/dds/topic/TopicDataType.hpp>
#include <fastdds/dds/topic/TypeSupport.hpp>

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <thread>

using namespace eprosima::fastdds::dds;
using eprosima::fastrtps::rtps::InstanceHandle_t;
using eprosima::fastrtps::rtps::SerializedPayload_t;

namespace
{

// A ROS 2 message with one field (std_msgs String or Float32), read only.
class OneFieldType : public TopicDataType
{
  public:
    explicit OneFieldType(bool is_string) : is_string_(is_string)
    {
        setName(is_string ? "std_msgs::msg::dds_::String_" : "std_msgs::msg::dds_::Float32_");
        m_typeSize = 4 + 4 + 4096;
        m_isGetKeyDefined = false;
    }

    bool serialize(void *, SerializedPayload_t *) override { return false; }

    bool deserialize(SerializedPayload_t *payload, void *data) override
    {
        auto *out = static_cast<std::string *>(data);
        eprosima::fastcdr::FastBuffer buffer(reinterpret_cast<char *>(payload->data),
                                             payload->length);
        eprosima::fastcdr::Cdr cdr(buffer, eprosima::fastcdr::Cdr::DEFAULT_ENDIAN,
                                   eprosima::fastcdr::CdrVersion::XCDRv1);
        try {
            cdr.read_encapsulation();
            if (is_string_) {
                cdr >> *out;
            } else {
                float value = 0.0F;
                cdr >> value;
                char text[32];
                std::snprintf(text, sizeof(text), "%.2f", static_cast<double>(value));
                *out = text;
            }
        } catch (...) {
            return false;
        }
        return true;
    }

    std::function<uint32_t()> getSerializedSizeProvider(void *) override
    {
        return [] { return 4U + 4U + 4096U; };
    }

    void *createData() override { return new std::string(); }
    void deleteData(void *data) override { delete static_cast<std::string *>(data); }
    bool getKey(void *, InstanceHandle_t *, bool) override { return false; }

  private:
    bool is_string_;
};

class Printer : public DataReaderListener
{
  public:
    Printer(std::string topic, long limit) : topic_(std::move(topic)), limit_(limit) {}

    void on_data_available(DataReader *reader) override
    {
        std::string value;
        SampleInfo info;
        while (reader->take_next_sample(&value, &info) == ReturnCode_t::RETCODE_OK) {
            if (info.valid_data) {
                std::printf("/%s: %s\n", topic_.c_str(), value.c_str());
                std::fflush(stdout);
                ++received_;
            }
        }
    }

    bool done() const { return limit_ > 0 && received_.load() >= limit_; }

  private:
    std::string topic_;
    long limit_;
    std::atomic<long> received_{0};
};

} // namespace

int main(int argc, char **argv)
{
    if (argc < 3 || (std::strcmp(argv[2], "string") != 0 && std::strcmp(argv[2], "float32") != 0)) {
        std::fprintf(stderr, "usage: %s <topic> string|float32 [count] [domain]\n", argv[0]);
        return EXIT_FAILURE;
    }
    const std::string topic = argv[1];
    const bool is_string = std::strcmp(argv[2], "string") == 0;
    const long limit = argc > 3 ? std::strtol(argv[3], nullptr, 10) : 0;
    const int domain = argc > 4 ? std::atoi(argv[4]) : 0;

    DomainParticipant *participant = DomainParticipantFactory::get_instance()->create_participant(
        domain, PARTICIPANT_QOS_DEFAULT);
    if (participant == nullptr) {
        std::fprintf(stderr, "dds_echo: cannot create a participant\n");
        return EXIT_FAILURE;
    }
    TypeSupport type(new OneFieldType(is_string));
    type.register_type(participant);
    Topic *dds_topic =
        participant->create_topic("rt/" + topic, type.get_type_name(), TOPIC_QOS_DEFAULT);
    Subscriber *subscriber = participant->create_subscriber(SUBSCRIBER_QOS_DEFAULT);
    DataReaderQos qos = DATAREADER_QOS_DEFAULT;
    qos.reliability().kind = RELIABLE_RELIABILITY_QOS;
    qos.durability().kind = VOLATILE_DURABILITY_QOS;
    Printer printer(topic, limit);
    DataReader *reader = (dds_topic != nullptr && subscriber != nullptr)
                             ? subscriber->create_datareader(dds_topic, qos, &printer)
                             : nullptr;
    if (reader == nullptr) {
        std::fprintf(stderr, "dds_echo: cannot create a reader for rt/%s\n", topic.c_str());
        return EXIT_FAILURE;
    }
    std::fprintf(stderr, "dds_echo: reading rt/%s (%s) on domain %d\n", topic.c_str(),
                 type.get_type_name().c_str(), domain);
    while (!printer.done()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    participant->delete_contained_entities();
    DomainParticipantFactory::get_instance()->delete_participant(participant);
    return EXIT_SUCCESS;
}
